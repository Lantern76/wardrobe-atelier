import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

private enum SizingSheetTarget: Identifiable {
    case create
    case edit(SizingProfile)

    var id: String {
        switch self {
        case .create: return "create-sizing"
        case .edit(let p): return "edit-sizing-\(p.id)"
        }
    }
}

public struct SizingAndOutfitsParityView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    // Studio Selections
    @State private var selectedTopId: String = ""
    @State private var selectedTrouserId: String = ""
    @State private var selectedFootwearId: String = ""
    @State private var selectedAccessoryId: String = ""
    @State private var outfitNameDraft: String = ""
    @State private var sizingSheetTarget: SizingSheetTarget? = nil

    public init(store: AtelierStore) {
        self.store = store
    }

    private var topCandidates: [ItemRecord] {
        store.items.filter { [.shirts, .knitwear, .outerwear, .tailoring].contains($0.category) }
    }

    private var trouserCandidates: [ItemRecord] {
        store.items.filter { $0.category == .trousers }
    }

    private var footwearCandidates: [ItemRecord] {
        store.items.filter { $0.category == .footwear }
    }

    private var accessoryCandidates: [ItemRecord] {
        store.items.filter { [.accessories, .outerwear, .tailoring, .other].contains($0.category) }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                sizingProfilesSection
                outfitPairingStudioSection
                savedOutfitsGallerySection
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
        }
        .onAppear(perform: synchronizeDefaultSelections)
        .onChange(of: store.items.count) { _, _ in
            synchronizeDefaultSelections()
        }
        .sheet(item: $sizingSheetTarget) { target in
            SizingProfileEditorSheet(store: store, target: target)
                .environment(\.atelierPalette, palette)
        }
    }

    // MARK: - Section 1: Tailored Sizing Profiles

    private var sizingProfilesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tailored Sizing & Millimeter Blueprints")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Reference shirt collar/sleeve, trouser rise/waist, and heritage footwear last benchmarks offline.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Button {
                    sizingSheetTarget = .create
                } label: {
                    Label("Add Measurement", systemImage: "plus")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
            }

            if store.sizes.isEmpty {
                VStack(spacing: 6) {
                    Text("No sizing profiles recorded yet")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Click Add Measurement above to record shirt neck/sleeve, trouser waist, or benchmark shoe lasts.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(palette.surfaceInset))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(palette.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                )
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 250, maximum: 360), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(store.sizes, id: \.id) { profile in
                        Button {
                            sizingSheetTarget = .edit(profile)
                        } label: {
                            sizingCard(profile: profile)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func sizingCard(profile: SizingProfile) -> some View {
        let mmSummary = formatMillimeterSummary(profile)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.label)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                    Text(profile.value)
                        .font(AtelierTypography.serif(size: 19, weight: .bold).monospacedDigit())
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                Image(systemName: "pencil")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.inkTertiary)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceElevated))
            }

            if !mmSummary.isEmpty {
                Text(mmSummary)
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.accentNavy)
                    .lineLimit(1)
            }

            if !profile.note.isEmpty {
                Text(profile.note)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func formatMillimeterSummary(_ p: SizingProfile) -> String {
        var parts: [String] = []
        if let chest = p.chestMm { parts.append(String(format: "Chest %.0fmm", chest)) }
        if let shoulder = p.shoulderMm { parts.append(String(format: "Shld %.0fmm", shoulder)) }
        if let waist = p.waistMm { parts.append(String(format: "Waist %.0fmm", waist)) }
        if let inseam = p.inseamMm { parts.append(String(format: "Inseam %.0fmm", inseam)) }
        if let foot = p.footLengthMm { parts.append(String(format: "Foot %.0fmm", foot)) }
        if let ball = p.ballGirthMm { parts.append(String(format: "Ball %.0fmm", ball)) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Section 2: Outfit Pairing Studio

    private var outfitPairingStudioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Outfit Pairing Studio")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Compose structured outfit pairings across tops, trousers, and welted footwear, or log multi-piece wears in 1 click.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Button {
                    randomizeStudioPairing()
                } label: {
                    Label("Randomize", systemImage: "shuffle")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    store.logStudioSelectionWear(
                        itemIds: [selectedTopId, selectedTrouserId, selectedFootwearId, selectedAccessoryId],
                        label: "current studio pairing"
                    )
                } label: {
                    Label("Wear Studio Pairing", systemImage: "plus")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 12) {
                outfitSlotColumn(
                    slotTitle: "TOP / SHIRT / KNIT",
                    candidates: topCandidates,
                    selection: $selectedTopId,
                    allowNone: false
                )
                outfitSlotColumn(
                    slotTitle: "TROUSERS",
                    candidates: trouserCandidates,
                    selection: $selectedTrouserId,
                    allowNone: false
                )
                outfitSlotColumn(
                    slotTitle: "FOOTWEAR",
                    candidates: footwearCandidates,
                    selection: $selectedFootwearId,
                    allowNone: false
                )
                outfitSlotColumn(
                    slotTitle: "OUTERWEAR / ACCESSORY",
                    candidates: accessoryCandidates,
                    selection: $selectedAccessoryId,
                    allowNone: true
                )
            }

            HStack(spacing: 10) {
                TextField("Outfit name (e.g. Autumn Flannel & Pebble Grain Derby)…", text: $outfitNameDraft)
                    .textFieldStyle(.plain)
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))

                Button {
                    saveCurrentStudioOutfit()
                } label: {
                    Label("Save Outfit", systemImage: "bookmark.fill")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentLeather))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func outfitSlotColumn(
        slotTitle: String,
        candidates: [ItemRecord],
        selection: Binding<String>,
        allowNone: Bool
    ) -> some View {
        let chosenItem = store.items.first(where: { $0.id == selection.wrappedValue })

        return VStack(alignment: .leading, spacing: 8) {
            Text(slotTitle)
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.5)
                .foregroundStyle(palette.inkSecondary)

            Picker("", selection: selection) {
                if allowNone || candidates.isEmpty {
                    Text(candidates.isEmpty ? "No pieces in category" : "None (Optional)").tag("")
                }
                ForEach(candidates, id: \.id) { candidate in
                    Text("\(candidate.name) (\(candidate.brand))").tag(candidate.id)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)

            if let item = chosenItem {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: item.category.sfSymbol)
                                .font(.system(size: 15))
                                .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                        Text("\(item.brand)\(item.sizeLabel.isEmpty ? "" : " · \(item.sizeLabel)")")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                        GarmentStatusBadge(status: item.status)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))
            } else {
                Text(allowNone ? "Optional layer slot" : "Add a piece in this category to pair.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset.opacity(0.6)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(palette.borderHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Section 3: Saved SpatialOutfits Gallery

    private var savedOutfitsGallerySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Saved Wardrobe Pairings (\(store.outfits.count))")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
            }

            if store.outfits.isEmpty {
                Text("No saved outfits yet. Choose pieces in the Studio above and click Save Outfit.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.vertical, 8)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300, maximum: 440), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(store.outfits, id: \.id) { outfit in
                        savedOutfitCard(outfit: outfit)
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func savedOutfitCard(outfit: SpatialOutfit) -> some View {
        let resolvedItems: [ItemRecord] = outfit.layers
            .sorted(by: { $0.zIndex < $1.zIndex })
            .compactMap { layer in store.items.first(where: { $0.id == layer.itemId }) }
        let allOwned = !resolvedItems.isEmpty && resolvedItems.allSatisfy { $0.status == .owned }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(outfit.name)
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)

                    Text(allOwned ? "Ready in Closet" : "Includes Incoming / Watchlist")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(allOwned ? palette.statusEmerald : palette.accentLeather)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule().fill((allOwned ? palette.statusEmerald : palette.accentLeather).opacity(0.12))
                        )
                }

                Spacer()

                Button {
                    store.deleteOutfit(id: outfit.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.dangerCrimson.opacity(0.85))
                        .padding(6)
                }
                .buttonStyle(.plain)
            }

            // Palette Swatches & Layer Breakdown
            VStack(alignment: .leading, spacing: 6) {
                ForEach(resolvedItems, id: \.id) { piece in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(OklchColorEngine.color(from: piece.material.oklchPrimary))
                            .frame(width: 10, height: 10)
                        Text(piece.category.displayLabel + ":")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                        Text(piece.name)
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }

            Divider().overlay(palette.borderHairline)

            HStack {
                Button {
                    loadOutfitIntoStudio(outfit)
                } label: {
                    Text("Load in Studio")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    store.logSavedOutfitWear(outfitId: outfit.id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                        Text("Log Outfit Wear")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    // MARK: - Studio Helpers

    private func synchronizeDefaultSelections() {
        if selectedTopId.isEmpty || !topCandidates.contains(where: { $0.id == selectedTopId }) {
            selectedTopId = topCandidates.first?.id ?? ""
        }
        if selectedTrouserId.isEmpty || !trouserCandidates.contains(where: { $0.id == selectedTrouserId }) {
            selectedTrouserId = trouserCandidates.first?.id ?? ""
        }
        if selectedFootwearId.isEmpty || !footwearCandidates.contains(where: { $0.id == selectedFootwearId }) {
            selectedFootwearId = footwearCandidates.first?.id ?? ""
        }
    }

    private func randomizeStudioPairing() {
        if let top = topCandidates.randomElement() { selectedTopId = top.id }
        if let tr = trouserCandidates.randomElement() { selectedTrouserId = tr.id }
        if let fw = footwearCandidates.randomElement() { selectedFootwearId = fw.id }
        if !accessoryCandidates.isEmpty {
            let candidatesExcludingTop = accessoryCandidates.filter { $0.id != selectedTopId }
            selectedAccessoryId = Bool.random() ? (candidatesExcludingTop.randomElement()?.id ?? "") : ""
        }
        AtelierHaptics.drawerTransition()
    }

    private func saveCurrentStudioOutfit() {
        let chosenIds = [selectedTopId, selectedTrouserId, selectedFootwearId, selectedAccessoryId]
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        let deduplicated = chosenIds.filter { seen.insert($0).inserted }

        guard !deduplicated.isEmpty else {
            store.presentToast("Add pieces to your closet before saving an outfit")
            return
        }

        let nowMs = AtelierStore.currentTimestampMs()
        let trimmedName = outfitNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Saved Pairing #\(store.outfits.count + 1)" : trimmedName

        let layers: [SpatialCanvasLayer] = deduplicated.enumerated().map { idx, itemId in
            SpatialCanvasLayer(
                itemId: itemId,
                zIndex: Int32(idx),
                x: Float(0.22 + Double(idx) * 0.18),
                y: Float(0.20 + Double(idx) * 0.22),
                scale: 1.0,
                rotationDeg: 0.0,
                relitAssetHash: nil
            )
        }

        let outfit = SpatialOutfit(
            id: "outfit-\(nowMs)-\(UUID().uuidString.prefix(4).lowercased())",
            name: finalName,
            layers: layers,
            createdAtMs: nowMs,
            updatedAtMs: nowMs
        )
        store.saveOutfit(outfit)
        outfitNameDraft = ""
    }

    private func loadOutfitIntoStudio(_ outfit: SpatialOutfit) {
        for layer in outfit.layers {
            guard let item = store.items.first(where: { $0.id == layer.itemId }) else { continue }
            if item.category == .trousers {
                selectedTrouserId = item.id
            } else if item.category == .footwear {
                selectedFootwearId = item.id
            } else if item.category == .accessories {
                selectedAccessoryId = item.id
            } else if [.shirts, .knitwear, .outerwear, .tailoring].contains(item.category) {
                selectedTopId = item.id
            }
        }
        store.presentToast("Loaded \"\(outfit.name)\" into Studio")
    }
}

// MARK: - Sizing Profile Add/Edit Sheet

private struct SizingProfileEditorSheet: View {
    @ObservedObject var store: AtelierStore
    let target: SizingSheetTarget

    @Environment(\.dismiss) private var dismiss
    @Environment(\.atelierPalette) private var palette

    @State private var label: String = ""
    @State private var value: String = ""
    @State private var note: String = ""
    @State private var category: GarmentCategory = .shirts

    @State private var chestMmText: String = ""
    @State private var shoulderMmText: String = ""
    @State private var sleeveMmText: String = ""
    @State private var waistMmText: String = ""
    @State private var inseamMmText: String = ""
    @State private var footLengthMmText: String = ""
    @State private var ballGirthMmText: String = ""

    private var existing: SizingProfile? {
        if case .edit(let p) = target { return p }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existing != nil ? "Edit Sizing Profile" : "Add Sizing Measurement")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)
            }
            .padding(18)

            Divider().overlay(palette.borderHairline)

            VStack(alignment: .leading, spacing: 12) {
                Picker("Category", selection: $category) {
                    ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                        Text(cat.displayLabel).tag(cat)
                    }
                }

                field("Measurement Label *", placeholder: "e.g. Dress Shirts, Welted Footwear", text: $label)
                field("Size / Fit Value *", placeholder: "e.g. 15.5 / 34, 34W × 31L, UK 8.5 E", text: $value)
                field("Fit Notes", placeholder: "e.g. Crockett & Jones 325 Last reference", text: $note)

                Divider().overlay(palette.borderHairline)

                Text("OPTIONAL MILLIMETER BLUEPRINT SPECS")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)

                if category == .footwear {
                    HStack(spacing: 10) {
                        field("Foot Length (mm)", placeholder: "273", text: $footLengthMmText)
                        field("Ball Girth (mm)", placeholder: "248", text: $ballGirthMmText)
                    }
                } else if category == .trousers {
                    HStack(spacing: 10) {
                        field("Waist (mm)", placeholder: "865", text: $waistMmText)
                        field("Inseam (mm)", placeholder: "787", text: $inseamMmText)
                    }
                } else {
                    HStack(spacing: 10) {
                        field("Chest (mm)", placeholder: "1080", text: $chestMmText)
                        field("Shoulder (mm)", placeholder: "465", text: $shoulderMmText)
                        field("Sleeve (mm)", placeholder: "865", text: $sleeveMmText)
                    }
                }
            }
            .padding(18)

            Divider().overlay(palette.borderHairline)

            HStack {
                if let ex = existing {
                    Button("Delete") {
                        store.deleteSizingProfile(id: ex.id)
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.dangerCrimson)
                }

                Spacer()

                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.bodyMedium)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 12)

                Button {
                    save()
                } label: {
                    Text("Save Profile")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentLeather))
                }
                .buttonStyle(.plain)
                .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty || value.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(18)
        }
        .frame(width: 470)
        .background(palette.surfaceElevated)
        .onAppear(perform: populate)
    }

    private func field(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkSecondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.body)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    private func populate() {
        guard let ex = existing else { return }
        label = ex.label
        value = ex.value
        note = ex.note
        category = ex.category
        chestMmText = ex.chestMm.map { String(format: "%.0f", $0) } ?? ""
        shoulderMmText = ex.shoulderMm.map { String(format: "%.0f", $0) } ?? ""
        sleeveMmText = ex.sleeveMm.map { String(format: "%.0f", $0) } ?? ""
        waistMmText = ex.waistMm.map { String(format: "%.0f", $0) } ?? ""
        inseamMmText = ex.inseamMm.map { String(format: "%.0f", $0) } ?? ""
        footLengthMmText = ex.footLengthMm.map { String(format: "%.0f", $0) } ?? ""
        ballGirthMmText = ex.ballGirthMm.map { String(format: "%.0f", $0) } ?? ""
    }

    private func parseMm(_ raw: String) -> Float? {
        Float(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func save() {
        let profile = SizingProfile(
            id: existing?.id ?? "sz-\(AtelierStore.currentTimestampMs())",
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            value: value.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            chestMm: parseMm(chestMmText),
            shoulderMm: parseMm(shoulderMmText),
            sleeveMm: parseMm(sleeveMmText),
            lengthMm: existing?.lengthMm,
            waistMm: parseMm(waistMmText),
            riseMm: existing?.riseMm,
            thighMm: existing?.thighMm,
            inseamMm: parseMm(inseamMmText),
            hemMm: existing?.hemMm,
            footLengthMm: parseMm(footLengthMmText),
            ballGirthMm: parseMm(ballGirthMmText),
            instepGirthMm: existing?.instepGirthMm,
            heelWidthMm: existing?.heelWidthMm,
            benchmarkLastId: existing?.benchmarkLastId
        )
        store.saveSizingProfile(profile)
        dismiss()
    }
}
