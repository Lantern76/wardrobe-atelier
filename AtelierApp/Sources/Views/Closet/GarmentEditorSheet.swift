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

    // Core Fields
    @State private var name: String = ""
    @State private var brand: String = ""
    @State private var category: GarmentCategory = .shirts
    @State private var sizeLabel: String = ""
    @State private var colorName: String = ""
    @State private var customHex: String = ""
    @State private var status: GarmentStatus = .owned
    @State private var season: SeasonTag = .allSeason
    @State private var favorite: Bool = false

    // Financials
    @State private var currency: CurrencyCode = .usd
    @State private var priceText: String = ""
    @State private var retailPriceText: String = ""
    @State private var shippingCostText: String = ""
    @State private var dutyUsdText: String = ""

    // Order & Shipment Provenance
    @State private var isOrderDisclosureExpanded: Bool = false
    @State private var orderRef: String = ""
    @State private var orderDate: String = ""
    @State private var carrier: String = ""
    @State private var tracking: String = ""
    @State private var trackingUrl: String = ""
    @State private var notes: String = ""

    // BLAKE3 Content-Addressed Media & Tier-0 Vision Telemetry (Zero Base64!)
    @State private var attachedMedia: [MediaAsset] = []
    @State private var previewImage: NSImage? = nil
    @State private var extractedPrimaryOklch: OklchColor? = nil
    @State private var extractedPaletteOklch: [OklchColor] = []
    @State private var fiberCompositionText: String = ""
    @State private var isFileImporterPresented: Bool = false
    @State private var isReceiptImporterPresented: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var isRunningVisionTask: Bool = false
    @State private var visionStatusBanner: String? = nil
    @State private var mediaErrorText: String? = nil

    public init(store: AtelierStore, mode: GarmentEditorMode) {
        self.store = store
        self.mode = mode
    }

    private var existingRecord: ItemRecord? {
        if case .edit(let record) = mode {
            return record
        }
        return nil
    }

    private var effectiveSwatchHex: String {
        let cleaned = customHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count == 7 && cleaned.hasPrefix("#") {
            return cleaned
        }
        return AtelierStore.inferDefaultHex(colorName: colorName, category: category)
    }

    private var liveInferredMaterial: MaterialProfile {
        var mat = inferMaterialFromDescription(
            colorName: colorName.isEmpty ? category.displayLabel : colorName,
            hex: effectiveSwatchHex,
            description: "\(name) \(fiberCompositionText) \(notes)",
            category: category
        )
        if let extractedPrimary = extractedPrimaryOklch {
            mat.oklchPrimary = extractedPrimary
            mat.oklchPalette = extractedPaletteOklch.isEmpty ? [extractedPrimary] : extractedPaletteOklch
        }
        let trimmedFiber = fiberCompositionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFiber.isEmpty {
            mat.fiberComposition = trimmedFiber
        }
        return mat
    }

    public var body: some View {
        VStack(spacing: 0) {
            sheetHeader

            Divider().overlay(palette.borderHairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    photoDropAndImporterZone
                    identityFormSection
                    financialsFormSection
                    shipmentDisclosureSection
                    notesFormSection
                }
                .padding(22)
            }

            Divider().overlay(palette.borderHairline)

            sheetFooter
        }
        .frame(width: 610, height: 690)
        .background(palette.surfaceElevated)
        .onAppear(perform: populateInitialValues)
        .onChange(of: status) { _, newStatus in
            if newStatus == .inTransit {
                isOrderDisclosureExpanded = true
            }
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                ingestLocalPhotoURL(url)
            }
        }
        .fileImporter(
            isPresented: $isReceiptImporterPresented,
            allowedContentTypes: [.image, .pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                runReceiptOrCareTagOCR(url)
            }
        }
    }

    // MARK: - Header

    private var sheetHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(existingRecord != nil ? "Edit Wardrobe Piece" : (status == .inTransit ? "Add Incoming Shipment Item" : "Catalogue New Piece"))
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text("Photos are ingested into your local content-addressed BLAKE3 vault without base64 bloat.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(palette.surfaceInset))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    // MARK: - Drag & Drop / FileImporter Photo Zone (Zero Base64)

    private var photoDropAndImporterZone: some View {
        let mat = liveInferredMaterial
        let swatchColor = OklchColorEngine.color(from: mat.oklchPrimary)

        return HStack(spacing: 14) {
            ZStack {
                if let img = previewImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 112, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(swatchColor.opacity(0.92))
                        .frame(width: 112, height: 92)
                        .atelierMaterialSwatch(
                            fabricType: mat.fabricType,
                            sheen: mat.sheen,
                            roughness: mat.roughness
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay {
                            VStack(spacing: 4) {
                                Image(systemName: category.sfSymbol)
                                    .font(.system(size: 22))
                                Text(mat.fabricType.displayLabel)
                                    .font(AtelierTypography.microBadge)
                                    .lineLimit(1)
                                    .padding(.horizontal, 4)
                            }
                            .foregroundStyle(mat.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                        }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isDropTargeted ? palette.accentLeather : palette.borderStrong, lineWidth: isDropTargeted ? 2 : 1)
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Garment Photo, Continuity Camera & Receipt OCR")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(palette.inkPrimary)

                    if isRunningVisionTask {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Text(
                    visionStatusBanner
                    ?? attachedMedia.first.map { "BLAKE3: \($0.blake3Hash.prefix(16))…\($0.cutoutHash != nil ? " · Cutout Isolated" : "")" }
                    ?? "Drop garment photo (auto foreground cutout & OKLCH) or receipt PDF (auto-fill)."
                )
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(visionStatusBanner != nil ? palette.accentNavy : palette.inkSecondary)
                .lineLimit(1)

                HStack(spacing: 7) {
                    Button {
                        isFileImporterPresented = true
                    } label: {
                        Label("Choose Photo…", systemImage: "photo.badge.plus")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        ContinuityCameraCoordinator.shared.presentCaptureMenu(
                            title: "iPhone Continuity Camera — Photo or Receipt"
                        ) { payload in
                            handleContinuityPayload(payload)
                        }
                    } label: {
                        Label("Continuity Camera", systemImage: "iphone.rear.camera")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.accentNavy)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        isReceiptImporterPresented = true
                    } label: {
                        Label("Auto-Fill Receipt / Tag…", systemImage: "doc.text.viewfinder")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.accentLeather)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if !attachedMedia.isEmpty {
                        Button {
                            attachedMedia.removeAll()
                            previewImage = nil
                            extractedPrimaryOklch = nil
                            extractedPaletteOklch = []
                            visionStatusBanner = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.dangerCrimson)
                        }
                        .buttonStyle(.plain)
                        .help("Remove attached photo")
                    }
                }

                if let err = mediaErrorText {
                    Text(err)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.dangerCrimson)
                }
            }

            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isDropTargeted ? palette.accentLeather.opacity(0.10) : palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? palette.accentLeather : palette.borderHairline,
                    style: StrokeStyle(lineWidth: 1.2, dash: isDropTargeted ? [6, 4] : [])
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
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
                        if fileURL.pathExtension.lowercased() == "pdf" {
                            runReceiptOrCareTagOCR(fileURL)
                        } else {
                            ingestLocalPhotoURL(fileURL)
                        }
                    }
                }
            }
            return true
        }
    }

    // MARK: - Garment Identity & Material Fields

    private var identityFormSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GARMENT IDENTITY & SARTORIAL SPECS")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 12) {
                labeledTextField("Piece Name *", placeholder: "e.g. Heavyweight Selvedge Oxford", text: $name)
                labeledTextField("Maker / Brand *", placeholder: "e.g. Drake's, Crockett & Jones", text: $brand)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Category")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                    Picker("", selection: $category) {
                        ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                            Text(cat.displayLabel).tag(cat)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Status")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                    Picker("", selection: $status) {
                        ForEach(GarmentStatus.allOrder, id: \.self) { st in
                            Text(st.displayLabel).tag(st)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Season")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                    Picker("", selection: $season) {
                        ForEach(SeasonTag.allOrder, id: \.self) { seas in
                            Text(seas.displayLabel).tag(seas)
                        }
                    }
                    .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                labeledTextField("Size / Last", placeholder: "e.g. 15.5/34, 34R, UK 8.5 E", text: $sizeLabel)
                labeledTextField("Color & Textile", placeholder: "e.g. Chestnut Pebble Grain", text: $colorName)
                labeledTextField("Fiber / Leather Tag", placeholder: "e.g. 100% Cashmere", text: $fiberCompositionText)
                labeledTextField("Swatch Hex", placeholder: effectiveSwatchHex, text: $customHex)
                    .frame(width: 112)
            }
        }
    }

    // MARK: - Financials & Multi-Currency Inputs

    private var financialsFormSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ACQUISITION FINANCIALS")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 10) {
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
                .frame(width: 96, alignment: .leading)

                labeledTextField("Price Paid", placeholder: "0.00", text: $priceText)
                labeledTextField("Retail MSRP", placeholder: "Optional", text: $retailPriceText)
                labeledTextField("Shipping", placeholder: "0.00", text: $shippingCostText)
                labeledTextField("Customs Duty (USD)", placeholder: "0.00", text: $dutyUsdText)
            }
        }
    }

    // MARK: - Expandable Order & Shipment Provenance

    private var shipmentDisclosureSection: some View {
        DisclosureGroup(isExpanded: $isOrderDisclosureExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    labeledTextField("Order Reference", placeholder: "e.g. Order #10482", text: $orderRef)
                    labeledTextField("Order Date", placeholder: "YYYY-MM-DD", text: $orderDate)
                }
                HStack(spacing: 12) {
                    labeledTextField("Carrier", placeholder: "e.g. DHL Express, UPS, Royal Mail", text: $carrier)
                    labeledTextField("Tracking Number", placeholder: "e.g. 1Z999AA10123456784", text: $tracking)
                }
                labeledTextField("Custom Tracking URL (Optional)", placeholder: "https://…", text: $trackingUrl)
            }
            .padding(.top, 10)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "shippingbox")
                    .foregroundStyle(palette.accentLeather)
                Text("Incoming Order & Carrier Tracking Provenance")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(palette.inkPrimary)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private var notesFormSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Tailoring, Fit & Provenance Notes")
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkSecondary)

            TextEditor(text: $notes)
                .font(AtelierTypography.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 72)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - Footer

    private var sheetFooter: some View {
        let canSave = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack {
            Toggle("Mark as Favorite", isOn: $favorite)
                .toggleStyle(.checkbox)
                .font(AtelierTypography.captionMedium)

            Spacer()

            Button("Cancel") {
                dismiss()
            }
            .buttonStyle(.plain)
            .font(AtelierTypography.bodyMedium)
            .foregroundStyle(palette.inkSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Button {
                commitSave()
            } label: {
                Text(existingRecord != nil ? "Save Changes" : "Add to Wardrobe")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(canSave ? palette.accentLeather : palette.inkTertiary)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers

    private func labeledTextField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func populateInitialValues() {
        switch mode {
        case .create(let presetStatus):
            if let preset = presetStatus {
                status = preset
                isOrderDisclosureExpanded = (preset == .inTransit)
            }
        case .edit(let record):
            name = record.name
            brand = record.brand
            category = record.category
            sizeLabel = record.sizeLabel
            colorName = record.material.colorName
            customHex = record.material.oklchPrimary.fallbackHex
            extractedPrimaryOklch = record.material.oklchPrimary
            extractedPaletteOklch = record.material.oklchPalette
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
            isOrderDisclosureExpanded = (!orderRef.isEmpty || !tracking.isEmpty || record.status == .inTransit)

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

    private func handleContinuityPayload(_ payload: ContinuityCapturePayload) {
        switch payload {
        case .capturedPhoto(let url):
            ingestLocalPhotoURL(url)
        case .scannedDocument(let url):
            runReceiptOrCareTagOCR(url)
        }
    }

    private func ingestLocalPhotoURL(_ url: URL) {
        mediaErrorText = nil
        isRunningVisionTask = true
        visionStatusBanner = "Isolating foreground cutout & extracting OKLCH palette…"
        Task { @MainActor in
            defer { isRunningVisionTask = false }
            do {
                let result = try await store.ingestPhotoWithVisionCutout(from: url, role: .primary)
                attachedMedia.insert(result.asset, at: 0)
                if let primary = result.primaryOklch {
                    extractedPrimaryOklch = primary
                    extractedPaletteOklch = result.paletteOklch
                    customHex = primary.fallbackHex
                    visionStatusBanner = "Foreground cutout isolated · OKLCH \(primary.fallbackHex)"
                } else {
                    visionStatusBanner = "Ingested BLAKE3 mipmaps"
                }
                previewImage = await store.loadThumbnail(for: result.asset, preferredWidthPx: 400)
            } catch {
                visionStatusBanner = nil
                mediaErrorText = error.localizedDescription
            }
        }
    }

    private func runReceiptOrCareTagOCR(_ url: URL) {
        mediaErrorText = nil
        isRunningVisionTask = true
        visionStatusBanner = "Recognizing receipt, customs & care-tag text on-device…"
        Task { @MainActor in
            defer { isRunningVisionTask = false }
            do {
                let meta = try await store.recognizeReceiptOrCareTagScoped(from: url)
                var filledFields: [String] = []

                if let iso = meta.currencyIso, !iso.isEmpty {
                    currency = CurrencyCode.fromIso(iso)
                    filledFields.append(currency.isoCode)
                }
                if let p = meta.price {
                    priceText = String(format: "%.2f", Double(p))
                    filledFields.append("price")
                }
                if let rp = meta.retailPrice {
                    retailPriceText = String(format: "%.2f", Double(rp))
                    filledFields.append("MSRP")
                }
                if let sc = meta.shippingCost {
                    shippingCostText = String(format: "%.2f", Double(sc))
                    filledFields.append("shipping")
                }
                if let duty = meta.dutyUsd {
                    dutyUsdText = String(format: "%.2f", Double(duty))
                    filledFields.append("duty")
                }
                if let ref = meta.orderRef, !ref.isEmpty {
                    orderRef = ref
                    isOrderDisclosureExpanded = true
                    filledFields.append("order #")
                }
                if let car = meta.carrier, !car.isEmpty {
                    carrier = car
                    isOrderDisclosureExpanded = true
                    filledFields.append("carrier")
                }
                if let trk = meta.tracking, !trk.isEmpty {
                    tracking = trk
                    isOrderDisclosureExpanded = true
                    filledFields.append("tracking")
                }
                if let fiber = meta.fiberComposition, !fiber.isEmpty {
                    fiberCompositionText = fiber
                    filledFields.append("fiber tag")
                }

                if url.pathExtension.lowercased() != "pdf",
                   let receiptAsset = try? store.ingestMedia(from: url, role: .receipt) {
                    attachedMedia.append(receiptAsset)
                }

                AtelierHaptics.careTaskCompleted()
                visionStatusBanner = filledFields.isEmpty
                    ? "OCR complete (no structured price/tag tokens detected)"
                    : "Auto-filled: \(filledFields.joined(separator: ", "))"
            } catch {
                visionStatusBanner = nil
                mediaErrorText = error.localizedDescription
            }
        }
    }

    private func parseMinor(_ raw: String, in cur: CurrencyCode) -> Int64? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
        guard !cleaned.isEmpty, let val = Double(cleaned), val >= 0 else { return nil }
        return cur.majorToMinor(val)
    }

    private func commitSave() {
        let nowMs = AtelierStore.currentTimestampMs()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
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
            hex: effectiveSwatchHex,
            description: "\(trimmedName) \(fiberCompositionText) \(notes)",
            category: category
        )
        if let extractedPrimary = extractedPrimaryOklch {
            material.oklchPrimary = extractedPrimary
            if !extractedPaletteOklch.isEmpty {
                material.oklchPalette = extractedPaletteOklch
            }
        }
        let trimmedFiber = fiberCompositionText.trimmingCharacters(in: .whitespacesAndNewlines)
        material.fiberComposition = trimmedFiber.isEmpty ? existingRecord?.material.fiberComposition : trimmedFiber

        let trimUrl = trackingUrl.trimmingCharacters(in: .whitespacesAndNewlines)

        let record = ItemRecord(
            id: existingRecord?.id ?? "item-\(nowMs)-\(UUID().uuidString.prefix(4).lowercased())",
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
        dismiss()
    }
}
