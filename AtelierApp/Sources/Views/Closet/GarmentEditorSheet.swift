import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

public struct GarmentEditorSheet: View {
    @ObservedObject public var store: AtelierStore
    public let mode: GarmentEditorMode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.atelierPalette) private var palette

    // Core 4-Field Quick Entry State
    @State private var brand: String = ""
    @State private var name: String = ""
    @State private var category: GarmentCategory = .shirts
    @State private var status: GarmentStatus = .owned
    @State private var season: SeasonTag = .allSeason
    @State private var sizeLabel: String = ""
    @State private var colorName: String = ""
    @State private var customHex: String = ""
    @State private var favorite: Bool = false

    // Live OKLCH Swatch Picker State
    @State private var isOklchPickerExpanded: Bool = false
    @State private var oklchL: Double = 0.34
    @State private var oklchC: Double = 0.045
    @State private var oklchH: Double = 252.0
    @State private var hasManualOklchOverride: Bool = false

    // Disclosure 1: Acquisition, Waybill & Commission Schedule
    @State private var isAcquisitionDisclosureExpanded: Bool = false
    @State private var currency: CurrencyCode = .usd
    @State private var priceText: String = ""
    @State private var retailPriceText: String = ""
    @State private var shippingCostText: String = ""
    @State private var dutyUsdText: String = ""
    @State private var orderRef: String = ""
    @State private var orderDate: String = ""
    @State private var carrier: String = ""
    @State private var tracking: String = ""
    @State private var trackingUrl: String = ""
    @State private var commissionStage: String = ""
    @State private var targetDispatchLabel: String = ""

    // Disclosure 2: Care Notes, Fiber Composition & Provenance Notes
    @State private var isCareDisclosureExpanded: Bool = false
    @State private var fiberCompositionText: String = ""
    @State private var notes: String = ""

    // Attached Photographs, 3D Scans & Receipt Assets
    @State private var attachedMedia: [MediaAsset] = []
    @State private var previewImage: NSImage? = nil
    @State private var extractedPrimaryOklch: OklchColor? = nil
    @State private var extractedPaletteOklch: [OklchColor] = []
    @State private var isUnifiedFileImporterPresented: Bool = false
    @State private var isReceiptImporterPresented: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var isProcessingIngestion: Bool = false
    @State private var ingestionStatusSummary: String? = nil
    @State private var mediaErrorText: String? = nil

    public init(store: AtelierStore, mode: GarmentEditorMode) {
        self.store = store
        self.mode = mode
    }

    private struct HouseGazetteerSuggestion: Identifiable, Equatable {
        let id: String
        let name: String
        let city: String
        let country: String
    }

    private static let heritageClothSwatches: [(label: String, hex: String)] = [
        ("Midnight Navy", "#1E2A3A"),
        ("Oxford Blue", "#7FA4C4"),
        ("Charcoal Flannel", "#3C4045"),
        ("Ecru Linen", "#EAE3D2"),
        ("Dark Oak Calf", "#4B2E1E"),
        ("Chestnut Grain", "#6E3B23"),
        ("Color 8 Cordovan", "#4A1C24"),
        ("Olive Waxed", "#3F4A36"),
        ("Camel Hair", "#B58E58"),
        ("Black Box Calf", "#1C1D20")
    ]

    private static var unifiedAllowedTypes: [UTType] {
        var types: [UTType] = [.image, .pdf]
        if let usdz = UTType(filenameExtension: "usdz") {
            types.append(usdz)
        }
        return types
    }

    private var existingRecord: ItemRecord? {
        if case .edit(let record) = mode {
            return record
        }
        return nil
    }

    private var hasAttached3DScan: Bool {
        attachedMedia.contains { $0.role == .turntable3D }
    }

    private var effectiveSwatchHex: String {
        let cleaned = customHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count == 7 && cleaned.hasPrefix("#") {
            return cleaned.uppercased()
        }
        return AtelierStore.inferDefaultHex(colorName: colorName, category: category)
    }

    private var activeOklchColor: OklchColor {
        if hasManualOklchOverride {
            let hex = Self.oklchToHex(l: oklchL, c: oklchC, hDegrees: oklchH)
            return OklchColor(l: Float(oklchL), c: Float(oklchC), h: Float(oklchH), fallbackHex: hex)
        }
        if let extracted = extractedPrimaryOklch {
            return extracted
        }
        return colorHexToOklch(hex: effectiveSwatchHex)
    }

    private var liveInferredMaterial: MaterialProfile {
        var mat = inferMaterialFromDescription(
            colorName: colorName.isEmpty ? category.displayLabel : colorName,
            hex: effectiveSwatchHex,
            description: "\(name) \(fiberCompositionText) \(notes)",
            category: category
        )
        let resolvedOklch = activeOklchColor
        mat.oklchPrimary = resolvedOklch
        if hasManualOklchOverride {
            mat.oklchPalette = [resolvedOklch]
        } else if !extractedPaletteOklch.isEmpty {
            mat.oklchPalette = extractedPaletteOklch
        } else {
            mat.oklchPalette = [resolvedOklch]
        }
        let trimmedFiber = fiberCompositionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFiber.isEmpty {
            mat.fiberComposition = trimmedFiber
        }
        return mat
    }

    private var gazetteerSuggestions: [HouseGazetteerSuggestion] {
        let trimmed = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [HouseGazetteerSuggestion] = []
        var seenNames = Set<String>()

        // 1. Direct offline Workshop & Mill Gazetteer lookup (`store.lookupGazetteer(query:)`)
        let gazetteerMatches = store.lookupGazetteer(query: trimmed)
            .filter { $0.role != "Hub" && $0.role != "Destination" }

        // 2. Saved & heritage Houses matching the query (`store.makers`)
        let makerMatches = store.makers.filter { maker in
            maker.name.localizedCaseInsensitiveContains(trimmed)
                || maker.workshopCity.localizedCaseInsensitiveContains(trimmed)
                || maker.country.localizedCaseInsensitiveContains(trimmed)
        }

        for maker in makerMatches {
            let lower = maker.name.lowercased()
            if lower != trimmed.lowercased(), !seenNames.contains(lower) {
                seenNames.insert(lower)
                results.append(
                    HouseGazetteerSuggestion(
                        id: "maker-\(maker.id)",
                        name: maker.name,
                        city: maker.workshopCity,
                        country: maker.country
                    )
                )
            }
        }

        for entry in gazetteerMatches {
            let lower = entry.displayName.lowercased()
            if lower != trimmed.lowercased(), !seenNames.contains(lower) {
                seenNames.insert(lower)
                results.append(
                    HouseGazetteerSuggestion(
                        id: "gaz-\(entry.key)",
                        name: entry.displayName,
                        city: entry.city,
                        country: entry.country
                    )
                )
            }
        }

        return Array(results.prefix(5))
    }

    private var matchedOriginCaption: String? {
        let trimmed = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let exactMaker = store.makers.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return "\(exactMaker.workshopCity), \(exactMaker.country)"
        }
        if let exactGaz = store.lookupGazetteer(query: trimmed).first(where: {
            $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            return "\(exactGaz.city), \(exactGaz.country)"
        }
        return nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            sheetHeader

            Rectangle()
                .fill(palette.goldHairline)
                .frame(height: 0.75)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    dropAndPreviewPlinth
                    fourFieldQuickEntrySection
                    acquisitionWaybillDisclosure
                    careAndProvenanceDisclosure
                }
                .padding(24)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            sheetFooter
        }
        .frame(width: 650, height: 730)
        .background(palette.surfaceElevated)
        .onAppear(perform: populateInitialValues)
        .onChange(of: status) { _, newStatus in
            if newStatus == .inTransit || newStatus == .commissioned {
                withAnimation(.easeOut(duration: 0.18)) {
                    isAcquisitionDisclosureExpanded = true
                }
            }
        }
        .onChange(of: colorName) { _, newColorName in
            guard !hasManualOklchOverride, extractedPrimaryOklch == nil else { return }
            let inferredHex = AtelierStore.inferDefaultHex(colorName: newColorName, category: category)
            syncOklchSliders(from: colorHexToOklch(hex: inferredHex), markManual: false)
        }
        .fileImporter(
            isPresented: $isUnifiedFileImporterPresented,
            allowedContentTypes: Self.unifiedAllowedTypes,
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                routeIncomingFileURL(url)
            }
        }
        .fileImporter(
            isPresented: $isReceiptImporterPresented,
            allowedContentTypes: [.image, .pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                runReceiptOrCareTagRecognition(url)
            }
        }
    }

    // MARK: - Architectural Sheet Header

    private var sheetHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headerEyebrow)
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Text(headerTitle)
                    .font(AtelierTypography.monographTitle)
                    .foregroundStyle(palette.inkPrimary)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 28, height: 28)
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
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var headerEyebrow: String {
        if existingRecord != nil {
            return "FOLIO SPECIFICATION"
        }
        switch status {
        case .commissioned: return "BESPOKE & MADE-TO-ORDER COMMISSION"
        case .inTransit: return "INCOMING DISPATCH & WAYBILL"
        case .watchlist: return "ACQUISITION WATCHLIST"
        case .owned, .archived: return "WARDROBE FOLIO ENTRY"
        }
    }

    private var headerTitle: String {
        if existingRecord != nil {
            return "Edit Wardrobe Piece"
        }
        switch status {
        case .commissioned: return "Record Commissioned Piece"
        case .inTransit: return "Record Incoming Dispatch"
        default: return "Catalogue Wardrobe Piece"
        }
    }

    // MARK: - Top Honed Marble Drop / Paste Plinth + Live Preview Plinth

    private var dropAndPreviewPlinth: some View {
        let mat = liveInferredMaterial
        let swatchColor = OklchColorEngine.color(from: mat.oklchPrimary)

        return HStack(alignment: .center, spacing: 16) {
            // Live Honed Marble Preview Plinth
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.surfaceInset)
                    .atelierHonedMarblePlinth(isDark: palette.isDark, veinSubtlety: 0.80)

                if let img = previewImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(10)
                        .shadow(
                            color: Color.black.opacity(palette.isDark ? 0.38 : 0.14),
                            radius: 6,
                            x: 0,
                            y: 4
                        )
                } else {
                    let isLight = mat.oklchPrimary.l > 0.70
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(swatchColor)
                            .atelierMaterialSwatch(
                                fabricType: mat.fabricType,
                                sheen: mat.sheen,
                                roughness: mat.roughness
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .strokeBorder(palette.goldHairline, lineWidth: 0.85)
                            )
                            .overlay {
                                Image(systemName: category.sfSymbol)
                                    .font(.system(size: 18, weight: .regular))
                                    .foregroundStyle(isLight ? Color.black.opacity(0.72) : Color.white.opacity(0.88))
                            }
                            .frame(width: 78, height: 64)

                        Text(mat.fabricType.displayLabel.uppercased())
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(0.8)
                            .foregroundStyle(palette.inkTertiary)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                    }
                }

                if hasAttached3DScan {
                    Text("3D USDZ")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(palette.surfaceElevated.opacity(0.92))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .strokeBorder(palette.goldHairline, lineWidth: 0.75)
                        )
                        .padding(6)
                }
            }
            .frame(width: 132, height: 136)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(palette.goldHairline, lineWidth: 0.85)
            )

            // Drop / Select / Paste Controls
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Drop or Select Photograph, 3D Scan or Receipt")
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)

                    if isProcessingIngestion {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Text(
                    ingestionStatusSummary
                        ?? "Isolates garment silhouettes and cloth color from photographs, attaches .usdz 3D scans, or extracts house, pricing, waybill, and fiber details from invoices and care tags."
                )
                .font(ingestionStatusSummary != nil ? AtelierTypography.folioIndex : AtelierTypography.caption)
                .foregroundStyle(ingestionStatusSummary != nil ? palette.accentGold : palette.inkSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 7) {
                    architecturalActionButton(
                        label: "Select File…",
                        symbol: "photo.on.rectangle"
                    ) {
                        isUnifiedFileImporterPresented = true
                    }

                    architecturalActionButton(
                        label: "Scan Receipt / Tag…",
                        symbol: "doc.text.viewfinder"
                    ) {
                        isReceiptImporterPresented = true
                    }

                    architecturalActionButton(
                        label: "Paste",
                        symbol: "doc.on.clipboard"
                    ) {
                        pasteFromClipboard()
                    }

                    architecturalActionButton(
                        label: "iPhone",
                        symbol: "iphone.rear.camera"
                    ) {
                        ContinuityCameraCoordinator.shared.presentCaptureMenu(
                            title: "Capture Photograph or Scan Receipt"
                        ) { payload in
                            handleContinuityPayload(payload)
                        }
                    }

                    if !attachedMedia.isEmpty {
                        Button {
                            attachedMedia.removeAll()
                            previewImage = nil
                            extractedPrimaryOklch = nil
                            extractedPaletteOklch = []
                            ingestionStatusSummary = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.dangerCrimson)
                                .frame(width: 26, height: 26)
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
                        .help("Remove attached media")
                    }
                }
                .padding(.top, 2)

                if let err = mediaErrorText {
                    Text(err)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.dangerCrimson)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .atelierCard(cornerRadius: 4, isHighlighted: isDropTargeted)
        .onDrop(of: [.fileURL, .pdf, .image], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
    }

    private func architecturalActionButton(
        label: String,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.accentGold)
                Text(label)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.surfaceInset)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(palette.borderStrong, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Core 4-Field Quick Entry

    private var fourFieldQuickEntrySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Row 1: House / Maker (with Gazetteer City & Country Autocomplete Chips) + Piece Name
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("HOUSE / MAKER")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkSecondary)

                        Spacer()

                        if let origin = matchedOriginCaption {
                            Text(origin)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                                .lineLimit(1)
                        }
                    }

                    architecturalTextField(
                        placeholder: "e.g. Crockett & Jones, Drake's, Ring Jacket",
                        text: $brand
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Text("PIECE NAME *")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)

                    architecturalTextField(
                        placeholder: "e.g. Pembroke Country Brogue",
                        text: $name
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Inline Gazetteer Autocomplete Chips (City & Country)
            let suggestions = gazetteerSuggestions
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(suggestions) { suggestion in
                            Button {
                                brand = suggestion.name
                            } label: {
                                HStack(spacing: 5) {
                                    Text(suggestion.name)
                                        .font(AtelierTypography.captionMedium)
                                        .foregroundStyle(palette.inkPrimary)
                                    Text("· \(suggestion.city), \(suggestion.country)")
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.accentGold)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(palette.surfaceInset)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(palette.goldHairline, lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Row 2: Category & Status (including .commissioned) + Season
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("CATEGORY")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)

                    Picker("", selection: $category) {
                        ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                            Text(cat.displayLabel).tag(cat)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Text("STATUS")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)

                    Picker("", selection: $status) {
                        ForEach(GarmentStatus.allOrder, id: \.self) { st in
                            Text(st.displayLabel).tag(st)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Text("SEASON")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)

                    Picker("", selection: $season) {
                        ForEach(SeasonTag.allOrder, id: \.self) { seas in
                            Text(seas.displayLabel).tag(seas)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Row 3: Stamped Size / Last & Color / Cloth (with Live OKLCH Swatch Picker)
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("STAMPED SIZE / LAST")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(palette.inkSecondary)

                    architecturalTextField(
                        placeholder: "e.g. UK 8.5 E · 325 Last, EU 50, 15.5/34",
                        text: $sizeLabel
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("COLOR / CLOTH")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkSecondary)
                        Spacer()
                        Text(activeOklchColor.fallbackHex)
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                    }

                    HStack(spacing: 8) {
                        architecturalTextField(
                            placeholder: "e.g. Dark Oak Calf, Charcoal Flannel",
                            text: $colorName
                        )

                        Button {
                            withAnimation(.easeOut(duration: 0.18)) {
                                if !isOklchPickerExpanded {
                                    syncOklchSliders(from: activeOklchColor, markManual: hasManualOklchOverride)
                                }
                                isOklchPickerExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(OklchColorEngine.color(from: activeOklchColor))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                            .strokeBorder(palette.borderStrong, lineWidth: 0.75)
                                    )

                                Image(systemName: isOklchPickerExpanded ? "chevron.up" : "slider.horizontal.3")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(palette.inkSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.surfaceInset)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isOklchPickerExpanded ? palette.accentGold.opacity(0.75) : palette.borderHairline,
                                        lineWidth: 0.85
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Adjust live perceptual OKLCH cloth swatch")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if isOklchPickerExpanded {
                liveOklchSwatchPanel
            }
        }
    }

    // MARK: - Live Perceptual OKLCH Swatch Picker

    private var liveOklchSwatchPanel: some View {
        let currentOklch = activeOklchColor
        let currentColor = OklchColorEngine.color(from: currentOklch)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PERCEPTUAL CLOTH SWATCH (OKLCH)")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                Text(
                    String(
                        format: "L %.2f · C %.3f · H %.0f° · %@",
                        currentOklch.l,
                        currentOklch.c,
                        currentOklch.h,
                        currentOklch.fallbackHex
                    )
                )
                .font(AtelierTypography.folioIndex)
                .foregroundStyle(palette.inkSecondary)
            }

            // Heritage Sartorial Swatch Presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Self.heritageClothSwatches, id: \.hex) { preset in
                        let presetOklch = colorHexToOklch(hex: preset.hex)
                        Button {
                            customHex = preset.hex
                            syncOklchSliders(from: presetOklch, markManual: true)
                            if colorName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                colorName = preset.label
                            }
                        } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(OklchColorEngine.color(from: presetOklch))
                                    .frame(width: 13, height: 13)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .strokeBorder(palette.borderStrong, lineWidth: 0.6)
                                    )
                                Text(preset.label)
                                    .font(AtelierTypography.caption)
                                    .foregroundStyle(palette.inkPrimary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.surfaceElevated)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Perceptual L / C / H Sliders
            HStack(spacing: 14) {
                oklchSliderColumn(
                    label: "LIGHTNESS",
                    valueText: String(format: "%.2f", oklchL),
                    value: Binding(
                        get: { oklchL },
                        set: { newVal in
                            oklchL = newVal
                            hasManualOklchOverride = true
                            customHex = Self.oklchToHex(l: oklchL, c: oklchC, hDegrees: oklchH)
                        }
                    ),
                    range: 0.10...0.96,
                    tint: currentColor
                )

                oklchSliderColumn(
                    label: "CHROMA",
                    valueText: String(format: "%.3f", oklchC),
                    value: Binding(
                        get: { oklchC },
                        set: { newVal in
                            oklchC = newVal
                            hasManualOklchOverride = true
                            customHex = Self.oklchToHex(l: oklchL, c: oklchC, hDegrees: oklchH)
                        }
                    ),
                    range: 0.0...0.24,
                    tint: currentColor
                )

                oklchSliderColumn(
                    label: "HUE",
                    valueText: String(format: "%.0f°", oklchH),
                    value: Binding(
                        get: { oklchH },
                        set: { newVal in
                            oklchH = newVal
                            hasManualOklchOverride = true
                            customHex = Self.oklchToHex(l: oklchL, c: oklchC, hDegrees: oklchH)
                        }
                    ),
                    range: 0.0...360.0,
                    tint: currentColor
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(palette.goldHairline, lineWidth: 0.85)
        )
    }

    private func oklchSliderColumn(
        label: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(0.8)
                    .foregroundStyle(palette.inkTertiary)
                Spacer()
                Text(valueText)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)
            }
            Slider(value: value, in: range)
                .tint(tint)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Disclosure 1: Acquisition, Waybill & Commission Schedule

    private var acquisitionWaybillDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    isAcquisitionDisclosureExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isAcquisitionDisclosureExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.accentGold)
                        .frame(width: 12)

                    Text("Acquisition, Waybill & Commission Schedule")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    if !priceText.isEmpty || !orderRef.isEmpty || status == .commissioned || status == .inTransit {
                        Text(status == .commissioned ? "COMMISSION" : (orderRef.isEmpty ? currency.isoCode : orderRef))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isAcquisitionDisclosureExpanded {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 12) {
                    // Multi-Currency Acquisition Financials
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Currency")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkSecondary)
                            Picker("", selection: $currency) {
                                ForEach(CurrencyCode.allOrder, id: \.self) { cur in
                                    Text(cur.isoCode).tag(cur)
                                }
                            }
                            .labelsHidden()
                        }
                        .frame(width: 92, alignment: .leading)

                        labeledField("Paid Price", placeholder: "0.00", text: $priceText)
                        labeledField("Retail Price", placeholder: "Optional", text: $retailPriceText)
                        labeledField("Shipping", placeholder: "0.00", text: $shippingCostText)
                        labeledField("Customs Duty (USD)", placeholder: "0.00", text: $dutyUsdText)
                    }

                    // Order Reference & Waybill Provenance
                    HStack(spacing: 12) {
                        labeledField("Order Ref", placeholder: "e.g. Order #10482", text: $orderRef)
                        labeledField("Order Date", placeholder: "YYYY-MM-DD", text: $orderDate)
                    }

                    HStack(spacing: 12) {
                        labeledField("Carrier", placeholder: "e.g. DHL Express, UPS, Royal Mail", text: $carrier)
                        labeledField("Tracking Number", placeholder: "Waybill or tracking code", text: $tracking)
                    }

                    labeledField("Tracking URL (Optional)", placeholder: "https://…", text: $trackingUrl)

                    if status == .commissioned || !commissionStage.isEmpty || !targetDispatchLabel.isEmpty {
                        HStack(spacing: 12) {
                            labeledField(
                                "Commission Stage",
                                placeholder: "e.g. Benchroom pattern cutting & lasting",
                                text: $commissionStage
                            )
                            labeledField(
                                "Scheduled Dispatch",
                                placeholder: "e.g. Autumn Dispatch · 8 Weeks",
                                text: $targetDispatchLabel
                            )
                        }
                    }
                }
                .padding(14)
            }
        }
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - Disclosure 2: Care Notes, Fiber Composition & Provenance Notes

    private var careAndProvenanceDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    isCareDisclosureExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isCareDisclosureExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.accentGold)
                        .frame(width: 12)

                    Text("Care Notes, Fiber Composition & Provenance Notes")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    if !fiberCompositionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(fiberCompositionText)
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                            .lineLimit(1)
                            .frame(maxWidth: 180, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isCareDisclosureExpanded {
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 12) {
                    labeledField(
                        "Fiber / Leather Composition",
                        placeholder: "e.g. 100% Two-Ply Scottish Cashmere, French Pebble Grain Calf",
                        text: $fiberCompositionText
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        Text("Care Notes, Tailoring & Provenance Notes")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)

                        TextEditor(text: $notes)
                            .font(AtelierTypography.body)
                            .foregroundStyle(palette.inkPrimary)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(height: 78)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.surfaceInset)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(palette.borderHairline, lineWidth: 0.85)
                            )
                    }
                }
                .padding(14)
            }
        }
        .atelierCard(cornerRadius: 4)
    }

    // MARK: - Sheet Footer

    private var sheetFooter: some View {
        let canSave = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 12) {
            Toggle("Favorite Folio", isOn: $favorite)
                .toggleStyle(.checkbox)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkSecondary)

            Spacer()

            Button("Cancel") {
                dismiss()
            }
            .buttonStyle(.plain)
            .font(AtelierTypography.bodyMedium)
            .foregroundStyle(palette.inkSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7.5)

            Button {
                commitSave()
            } label: {
                Text(existingRecord != nil ? "Save Folio" : "Catalogue Piece")
                    .font(AtelierTypography.bodyMedium)
                    .foregroundStyle(canSave ? palette.canvas : palette.inkTertiary)
                    .padding(.horizontal, 18)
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
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    // MARK: - Reusable Architectural Input Helpers

    private func architecturalTextField(placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(AtelierTypography.body)
            .foregroundStyle(palette.inkPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.surfaceInset)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 0.85)
            )
    }

    private func labeledField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkSecondary)
            architecturalTextField(placeholder: placeholder, text: text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func syncOklchSliders(from oklch: OklchColor, markManual: Bool) {
        oklchL = Double(oklch.l)
        oklchC = Double(oklch.c)
        oklchH = Double(oklch.h)
        hasManualOklchOverride = markManual
    }

    private static func oklchToHex(l: Double, c: Double, hDegrees: Double) -> String {
        let clampedL = min(max(l, 0.0), 1.0)
        let clampedC = max(c, 0.0)
        let hRad = hDegrees * .pi / 180.0

        let a = clampedC * cos(hRad)
        let b = clampedC * sin(hRad)

        let lPrime = clampedL + 0.3963377774 * a + 0.2158037573 * b
        let mPrime = clampedL - 0.1055613458 * a - 0.0638541728 * b
        let sPrime = clampedL - 0.0894841775 * a - 1.2914855480 * b

        let lLin = lPrime * lPrime * lPrime
        let mLin = mPrime * mPrime * mPrime
        let sLin = sPrime * sPrime * sPrime

        let rLin = +4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin
        let gLin = -1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin
        let bLin = -0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin

        func encodeSrgb8(_ linear: Double) -> Int {
            let clamped = min(max(linear, 0.0), 1.0)
            let srgb: Double
            if clamped <= 0.0031308 {
                srgb = 12.92 * clamped
            } else {
                srgb = 1.055 * pow(clamped, 1.0 / 2.4) - 0.055
            }
            return Int((min(max(srgb, 0.0), 1.0) * 255.0).rounded())
        }

        return String(
            format: "#%02X%02X%02X",
            encodeSrgb8(rLin),
            encodeSrgb8(gLin),
            encodeSrgb8(bLin)
        )
    }

    // MARK: - Initial Hydration

    private func populateInitialValues() {
        switch mode {
        case .create(let presetStatus):
            if let preset = presetStatus {
                status = preset
                isAcquisitionDisclosureExpanded = (preset == .inTransit || preset == .commissioned)
            }
            let defaultOklch = colorHexToOklch(hex: effectiveSwatchHex)
            syncOklchSliders(from: defaultOklch, markManual: false)

        case .edit(let record):
            name = record.name
            brand = record.brand == "Unbranded" ? "" : record.brand
            category = record.category
            sizeLabel = record.sizeLabel
            colorName = record.material.colorName
            customHex = record.material.oklchPrimary.fallbackHex
            extractedPrimaryOklch = record.material.oklchPrimary
            extractedPaletteOklch = record.material.oklchPalette
            syncOklchSliders(from: record.material.oklchPrimary, markManual: false)
            fiberCompositionText = record.material.fiberComposition ?? ""
            status = record.status
            season = record.season
            favorite = record.favorite
            currency = record.financials.currency

            if let p = record.financials.priceMinor {
                priceText = String(format: "%.2f", record.financials.currency.minorToMajor(p))
            }
            if let rp = record.financials.retailPriceMinor {
                retailPriceText = String(format: "%.2f", record.financials.currency.minorToMajor(rp))
            }
            if let sp = record.financials.shippingMinor {
                shippingCostText = String(format: "%.2f", record.financials.currency.minorToMajor(sp))
            }
            if let dp = record.financials.dutyUsdMinor {
                dutyUsdText = String(format: "%.2f", CurrencyCode.usd.minorToMajor(dp))
            }

            orderRef = record.shipment.orderRef
            orderDate = record.shipment.orderDate
            carrier = record.shipment.carrier
            tracking = record.shipment.tracking
            trackingUrl = record.shipment.trackingUrl ?? ""
            notes = record.notes
            attachedMedia = record.media

            if let existingDossier = store.itemDossiers[record.id] {
                commissionStage = existingDossier.commissionStage ?? ""
                targetDispatchLabel = existingDossier.targetDispatchLabel ?? ""
            }

            let hasExistingFinancialOrWaybillData = record.financials.priceMinor != nil
                || record.financials.retailPriceMinor != nil
                || record.financials.shippingMinor != nil
                || record.financials.dutyUsdMinor != nil
                || !orderRef.isEmpty
                || !orderDate.isEmpty
                || !carrier.isEmpty
                || !tracking.isEmpty
                || !commissionStage.isEmpty
                || !targetDispatchLabel.isEmpty

            isAcquisitionDisclosureExpanded = hasExistingFinancialOrWaybillData
                || record.status == .inTransit
                || record.status == .commissioned

            isCareDisclosureExpanded = !fiberCompositionText.isEmpty || !notes.isEmpty

            if let primary = record.primaryMediaAsset {
                Task {
                    previewImage = await store.loadThumbnail(for: primary, preferredWidthPx: 400)
                }
            }
        }

        if let pendingPayload = store.pendingContinuityPayload {
            store.pendingContinuityPayload = nil
            handleContinuityPayload(pendingPayload)
        }
    }

    // MARK: - Unified Drop, Paste, Continuity & Ingestion Routing

    private func handleContinuityPayload(_ payload: ContinuityCapturePayload) {
        switch payload {
        case .capturedPhoto(let url):
            ingestGarmentPhotoURL(url)
        case .scannedDocument(let url):
            runReceiptOrCareTagRecognition(url)
        }
    }

    private func routeIncomingFileURL(_ fileURL: URL) {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "usdz" {
            ingest3DScanURL(fileURL)
        } else if ext == "pdf" {
            runReceiptOrCareTagRecognition(fileURL)
        } else {
            ingestGarmentPhotoURL(fileURL)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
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

                if let fileURL = resolvedURL {
                    Task { @MainActor in
                        self.routeIncomingFileURL(fileURL)
                    }
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.pdf.identifier) { data, _ in
                guard let data, !data.isEmpty else { return }
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("atelier-receipt-\(UUID().uuidString).pdf")
                do {
                    try data.write(to: tmpURL, options: .atomic)
                    Task { @MainActor in
                        self.runReceiptOrCareTagRecognition(tmpURL, removeAfterwards: true)
                    }
                } catch {
                    return
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, !data.isEmpty else { return }
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("atelier-photo-\(UUID().uuidString).png")
                do {
                    try data.write(to: tmpURL, options: .atomic)
                    Task { @MainActor in
                        self.ingestGarmentPhotoURL(tmpURL, removeAfterwards: true)
                    }
                } catch {
                    return
                }
            }
            return true
        }

        return false
    }

    private func pasteFromClipboard() {
        mediaErrorText = nil
        let pb = NSPasteboard.general

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let firstFile = urls.first(where: { $0.isFileURL }) {
            routeIncomingFileURL(firstFile)
            return
        }

        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("atelier-paste-\(UUID().uuidString).png")
            do {
                try pngData.write(to: tmpURL, options: .atomic)
                ingestGarmentPhotoURL(tmpURL, removeAfterwards: true)
                return
            } catch {
                mediaErrorText = error.localizedDescription
                return
            }
        }

        if let rawString = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawString.isEmpty {
            let meta = Tier0VisionPipeline.parseReceiptOrCareTagText(rawString)
            applyRecognizedReceiptMetadata(meta)
            return
        }

        mediaErrorText = "Clipboard does not contain a photograph, .usdz scan, PDF receipt, or invoice text."
    }

    private func ingestGarmentPhotoURL(_ url: URL, removeAfterwards: Bool = false) {
        mediaErrorText = nil
        isProcessingIngestion = true
        ingestionStatusSummary = "Isolating garment silhouette and extracting cloth color…"
        Task { @MainActor in
            defer {
                isProcessingIngestion = false
                if removeAfterwards {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            do {
                let result = try await store.ingestPhotoWithVisionCutout(from: url, role: .primary)
                attachedMedia.insert(result.asset, at: 0)
                if let primary = result.primaryOklch {
                    extractedPrimaryOklch = primary
                    extractedPaletteOklch = result.paletteOklch
                    customHex = primary.fallbackHex
                    syncOklchSliders(from: primary, markManual: false)
                    ingestionStatusSummary = "Silhouette isolated · Cloth swatch \(primary.fallbackHex)"
                } else {
                    ingestionStatusSummary = "Photograph attached to folio"
                }
                previewImage = await store.loadThumbnail(for: result.asset, preferredWidthPx: 400)
            } catch {
                ingestionStatusSummary = nil
                mediaErrorText = error.localizedDescription
            }
        }
    }

    private func ingest3DScanURL(_ url: URL) {
        mediaErrorText = nil
        isProcessingIngestion = true
        defer { isProcessingIngestion = false }
        do {
            let usdzAsset = try store.ingestMedia(from: url, role: .turntable3D)
            _ = store.resolveTurntable3DModelURL(for: usdzAsset)
            attachedMedia.removeAll { $0.role == .turntable3D }
            attachedMedia.append(usdzAsset)
            AtelierHaptics.careTaskCompleted()
            ingestionStatusSummary = "Attached 3D scan (\(url.lastPathComponent))"
        } catch {
            ingestionStatusSummary = nil
            mediaErrorText = error.localizedDescription
        }
    }

    private func runReceiptOrCareTagRecognition(_ url: URL, removeAfterwards: Bool = false) {
        mediaErrorText = nil
        isProcessingIngestion = true
        ingestionStatusSummary = "Reading house, pricing, waybill, and fiber composition…"
        Task { @MainActor in
            defer {
                isProcessingIngestion = false
                if removeAfterwards {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            do {
                let meta = try await store.recognizeReceiptOrCareTagScoped(from: url)
                if url.pathExtension.lowercased() != "pdf",
                   let receiptAsset = try? store.ingestMedia(from: url, role: .receipt) {
                    attachedMedia.append(receiptAsset)
                }
                applyRecognizedReceiptMetadata(meta)
            } catch {
                ingestionStatusSummary = nil
                mediaErrorText = error.localizedDescription
            }
        }
    }

    private func applyRecognizedReceiptMetadata(_ meta: ExtractedReceiptMetadata) {
        var populated: [String] = []

        if brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let detectedHouse = matchHouseFromRecognizedText(meta.rawRecognizedText) {
            brand = detectedHouse
            populated.append("house")
        }
        if let iso = meta.currencyIso, !iso.isEmpty {
            currency = CurrencyCode.fromIso(iso)
            populated.append(currency.isoCode)
        }
        if let p = meta.price {
            priceText = String(format: "%.2f", p)
            isAcquisitionDisclosureExpanded = true
            populated.append("price")
        }
        if let rp = meta.retailPrice {
            retailPriceText = String(format: "%.2f", rp)
            isAcquisitionDisclosureExpanded = true
            populated.append("retail")
        }
        if let sc = meta.shippingCost {
            shippingCostText = String(format: "%.2f", sc)
            isAcquisitionDisclosureExpanded = true
            populated.append("shipping")
        }
        if let duty = meta.dutyUsd {
            dutyUsdText = String(format: "%.2f", duty)
            isAcquisitionDisclosureExpanded = true
            populated.append("duty")
        }
        if let ref = meta.orderRef, !ref.isEmpty {
            orderRef = ref
            isAcquisitionDisclosureExpanded = true
            populated.append("order ref")
        }
        if let car = meta.carrier, !car.isEmpty {
            carrier = car
            isAcquisitionDisclosureExpanded = true
            populated.append("carrier")
        }
        if let trk = meta.tracking, !trk.isEmpty {
            tracking = trk
            isAcquisitionDisclosureExpanded = true
            populated.append("tracking")
        }
        if let fiber = meta.fiberComposition, !fiber.isEmpty {
            fiberCompositionText = fiber
            isCareDisclosureExpanded = true
            populated.append("fiber composition")
        }

        AtelierHaptics.careTaskCompleted()
        ingestionStatusSummary = populated.isEmpty
            ? "Scan complete — no structured invoice or care tokens detected"
            : "Filled from document: \(populated.joined(separator: ", "))"
    }

    private func matchHouseFromRecognizedText(_ rawText: String) -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        for maker in store.makers where trimmed.localizedCaseInsensitiveContains(maker.name) {
            return maker.name
        }

        let allGazetteer = store.lookupGazetteer(query: "")
            .filter { $0.role != "Hub" && $0.role != "Destination" }
        for entry in allGazetteer where trimmed.localizedCaseInsensitiveContains(entry.displayName) {
            return entry.displayName
        }

        return nil
    }

    // MARK: - Persistence

    private func parseMinor(_ raw: String, in cur: CurrencyCode) -> Int64? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
        guard !cleaned.isEmpty, let val = Double(cleaned), val >= 0 else { return nil }
        return cur.majorToMinor(val)
    }

    private func commitSave() {
        let nowMs = AtelierStore.currentTimestampMs()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedBrand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalBrand = trimmedBrand.isEmpty ? "Unbranded" : trimmedBrand
        let finalColor = colorName.trimmingCharacters(in: .whitespacesAndNewlines)

        let priceMinor = parseMinor(priceText, in: currency)
        let retailMinor = parseMinor(retailPriceText, in: currency)
        let shipMinor = parseMinor(shippingCostText, in: currency)
        let dutyMinor = parseMinor(dutyUsdText, in: .usd)

        var landedMinor: Int64? = priceMinor
        if let base = priceMinor {
            var sum = base + (shipMinor ?? 0)
            if let d = dutyMinor, d > 0 {
                if currency == .usd {
                    sum += d
                } else {
                    let usdMajor = CurrencyCode.usd.minorToMajor(d)
                    sum += currency.majorToMinor(usdMajor / currency.approxUsdRate)
                }
            }
            landedMinor = sum
        }

        var material = inferMaterialFromDescription(
            colorName: finalColor.isEmpty ? category.displayLabel : finalColor,
            hex: activeOklchColor.fallbackHex,
            description: "\(trimmedName) \(fiberCompositionText) \(notes)",
            category: category
        )
        let chosenOklch = activeOklchColor
        material.oklchPrimary = chosenOklch
        if hasManualOklchOverride {
            material.oklchPalette = [chosenOklch]
        } else if !extractedPaletteOklch.isEmpty {
            material.oklchPalette = extractedPaletteOklch
        } else {
            material.oklchPalette = [chosenOklch]
        }

        let trimmedFiber = fiberCompositionText.trimmingCharacters(in: .whitespacesAndNewlines)
        material.fiberComposition = trimmedFiber.isEmpty ? existingRecord?.material.fiberComposition : trimmedFiber

        let trimUrl = trackingUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let itemId = existingRecord?.id ?? "item-\(nowMs)-\(UUID().uuidString.prefix(4).lowercased())"

        let record = ItemRecord(
            id: itemId,
            name: trimmedName,
            brand: finalBrand,
            category: category,
            categoryLabel: category.displayLabel,
            sizeLabel: sizeLabel.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status,
            season: season,
            favorite: favorite,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            material: material,
            financials: AcquisitionFinancials(
                priceMinor: priceMinor,
                retailPriceMinor: retailMinor,
                shippingMinor: shipMinor,
                dutyUsdMinor: dutyMinor,
                currency: currency,
                computedLandedMinor: landedMinor
            ),
            shipment: ShipmentProvenance(
                orderRef: orderRef.trimmingCharacters(in: .whitespacesAndNewlines),
                orderDate: orderDate.trimmingCharacters(in: .whitespacesAndNewlines),
                carrier: carrier.trimmingCharacters(in: .whitespacesAndNewlines),
                tracking: tracking.trimmingCharacters(in: .whitespacesAndNewlines),
                trackingUrl: trimUrl.isEmpty ? nil : trimUrl
            ),
            care: existingRecord?.care ?? CareStateSnapshot(
                completedTaskIds: [],
                lastConditionedAtMs: nil,
                cedarRestUntilMs: nil,
                wearsSinceConditioning: 0,
                rainExposuresSinceConditioning: 0,
                needsConditioningAlert: false,
                conditioningAlertMessage: nil
            ),
            media: attachedMedia,
            wearCount: existingRecord?.wearCount ?? 0,
            lastWornMs: existingRecord?.lastWornMs,
            lastWornLabel: existingRecord?.lastWornLabel,
            embeddingSiglip2: existingRecord?.embeddingSiglip2,
            createdAtMs: existingRecord?.createdAtMs ?? nowMs,
            updatedAtMs: nowMs
        )

        store.saveItem(record, isNew: existingRecord == nil)

        let trimmedStage = commissionStage.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDispatch = targetDispatchLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if status == .commissioned || !trimmedStage.isEmpty || !trimmedDispatch.isEmpty || store.itemDossiers[record.id] != nil {
            var dossier = store.dossier(for: record)
            dossier.commissionStage = trimmedStage.isEmpty ? (status == .commissioned ? dossier.commissionStage : nil) : trimmedStage
            dossier.targetDispatchLabel = trimmedDispatch.isEmpty ? (status == .commissioned ? dossier.targetDispatchLabel : nil) : trimmedDispatch
            store.saveItemDossier(dossier)
        }

        dismiss()
    }
}
