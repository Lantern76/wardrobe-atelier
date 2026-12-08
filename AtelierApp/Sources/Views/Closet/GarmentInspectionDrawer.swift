import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

public struct GarmentInspectionDrawer: View {
    @ObservedObject public var store: AtelierStore
    public let item: ItemRecord
    public let morphNamespace: Namespace.ID

    @Environment(\.atelierPalette) private var palette
    @ObservedObject private var photogrammetry = PhotogrammetryReconstructionCoordinator.shared
    @State private var highResImage: NSImage? = nil
    @State private var isPhotoImporterPresented: Bool = false
    @State private var isSigningProvenance: Bool = false
    @State private var provenanceErrorMessage: String? = nil
    @State private var isMerkleLeavesExpanded: Bool = false

    public init(store: AtelierStore, item: ItemRecord, morphNamespace: Namespace.ID) {
        self.store = store
        self.item = item
        self.morphNamespace = morphNamespace
    }

    private var primarySwatchColor: Color {
        OklchColorEngine.color(from: item.material.oklchPrimary)
    }

    public var body: some View {
        ZStack {
            VisualEffectVibrancyView(material: .headerView, blendingMode: .withinWindow)
            palette.surfaceElevated.opacity(palette.isDark ? 0.90 : 0.94)

            VStack(spacing: 0) {
                drawerHeader

                Divider().overlay(palette.borderHairline)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        heroMediaSection

                        if item.care.cedarRestUntilMs != nil {
                            CedarRestHaloBadge(
                                cedarRestUntilMs: item.care.cedarRestUntilMs,
                                compact: false
                            )
                        }

                        telemetryGrid
                        oklchAndTextileSection
                        heritageTurntableSection
                        ChronoPatinaSectionView(item: item, store: store)
                        TactileCareRitualView(item: item, store: store)
                        financialBreakdownSection
                        cryptographicProvenanceSection

                        if hasProvenanceOrNotes {
                            provenanceAndNotesSection
                        }
                    }
                    .padding(20)
                }

                Divider().overlay(palette.borderHairline)

                drawerFooterBar
            }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(palette.borderStrong)
                .frame(width: 1)
        }
        .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.16), radius: 22, x: -6, y: 0)
        .task(id: "\(item.id)-\(item.primaryMediaAsset?.blake3Hash ?? "none")-\(item.primaryMediaAsset?.cutoutHash ?? "raw")") {
            if let asset = item.primaryMediaAsset {
                highResImage = await store.loadThumbnail(for: asset, preferredWidthPx: 1600)
            } else {
                highResImage = nil
            }
        }
        .fileImporter(
            isPresented: $isPhotoImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                store.attachPhoto(to: item.id, fileURL: url)
            }
        }
    }

    // MARK: - Header

    private var drawerHeader: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.brand.uppercased()) · \(item.category.displayLabel.uppercased())")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.7)
                    .foregroundStyle(palette.accentLeather)

                Text(item.name)
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button {
                store.toggleFavorite(for: item.id)
            } label: {
                Image(systemName: item.favorite ? "heart.fill" : "heart")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(item.favorite ? palette.accentLeather : palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.surfaceInset))
            }
            .buttonStyle(.plain)

            Button {
                store.closeInspectionDrawer()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(palette.surfaceInset))
            }
            .buttonStyle(.plain)
            .help("Close Inspection Drawer (Esc)")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    // MARK: - Shared-Element Morph Target Hero Media

    private var heroMediaSection: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let img = highResImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 245)
                        .clipped()
                } else {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(primarySwatchColor)
                                .frame(width: 54, height: 54)
                                .atelierMaterialSwatch(
                                    fabricType: item.material.fabricType,
                                    sheen: item.material.sheen,
                                    roughness: item.material.roughness
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.5)
                                )
                            Image(systemName: item.category.sfSymbol)
                                .font(.system(size: 22))
                                .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.material.colorName.isEmpty ? item.category.displayLabel : item.material.colorName)
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("\(item.material.fabricType.displayLabel) · Size \(item.sizeLabel.isEmpty ? "Standard" : item.sizeLabel)")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(palette.surfaceInset)
                }
            }
            .matchedGeometryEffect(
                id: "garment-hero-\(item.id)",
                in: morphNamespace,
                isSource: store.inspectedItemId == item.id
            )
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 1)
            )

            HStack(spacing: 6) {
                Button {
                    TearOffPanelController.shared.toggleOpticalLoupe(store: store, for: item)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accentLeather)
                        Text("Loupe (Space)")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.surfaceElevated.opacity(0.94))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Open 2.5×–4.0× Floating Optical Weave & Stitching Loupe (Spacebar)")

                Button {
                    ContinuityCameraCoordinator.shared.presentCaptureMenu(
                        title: "Continuity Camera — \(item.name)"
                    ) { payload in
                        switch payload {
                        case .capturedPhoto(let url):
                            Task { @MainActor in
                                await store.attachPhotoWithVisionCutout(to: item.id, fileURL: url)
                            }
                        case .scannedDocument(let url):
                            Task { @MainActor in
                                await store.scanAndApplyReceiptOrCareTag(to: item.id, from: url)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "iphone.rear.camera")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accentNavy)
                        Text("Continuity")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.surfaceElevated.opacity(0.94))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    isPhotoImporterPresented = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accentLeather)
                        Text(highResImage == nil ? "Attach Photo" : "Replace")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.surfaceElevated.opacity(0.94))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(10)
        }
    }

    // MARK: - 4-Card Telemetry Grid

    private var telemetryGrid: some View {
        let cpwStr = item.costPerWearMinor.map { item.financials.currency.formatMinor($0) } ?? "Log 1st wear"

        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            telemetryCell(label: "Status", value: item.status.displayLabel, valueColor: palette.inkPrimary)
            telemetryCell(label: "Size / Fit", value: item.sizeLabel.isEmpty ? "—" : item.sizeLabel, valueColor: palette.inkPrimary)
            telemetryCell(
                label: "Wears Logged",
                value: "\(item.wearCount)\(item.lastWornLabel.map { " · \($0)" } ?? "")",
                valueColor: palette.inkPrimary
            )
            telemetryCell(label: "Cost / Wear", value: cpwStr, valueColor: palette.accentNavy, isMono: true)
        }
    }

    private func telemetryCell(label: String, value: String, valueColor: Color, isMono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
            Text(value)
                .font(isMono ? AtelierTypography.ledgerNumber : AtelierTypography.bodySemibold)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    // MARK: - Perceptual OKLCH Palette Stops & Textile Physics

    private var oklchAndTextileSection: some View {
        let stops = item.material.oklchPalette.isEmpty ? [item.material.oklchPrimary] : item.material.oklchPalette
        let p = item.material.oklchPrimary

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PERCEPTUAL OKLCH & TEXTILE PROFILE")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text(String(format: "L %.2f · C %.3f · H %.0f°", p.l, p.c, p.h))
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)
            }

            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(primarySwatchColor)
                    .frame(width: 34, height: 34)
                    .atelierMaterialSwatch(
                        fabricType: item.material.fabricType,
                        sheen: item.material.sheen,
                        roughness: item.material.roughness
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderStrong, lineWidth: 1))

                HStack(spacing: -4) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                        Circle()
                            .fill(OklchColorEngine.color(from: stop))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(palette.surfaceElevated, lineWidth: 2))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(item.material.colorName) · \(item.material.fabricType.displayLabel)")
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(palette.inkPrimary)
                    Text(String(format: "Sheen %.0f%% · Roughness %.0f%% · %@", item.material.sheen * 100, item.material.roughness * 100, item.season.displayLabel))
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                    if let fiber = item.material.fiberComposition, !fiber.isEmpty {
                        Text("Composition: \(fiber)")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.accentNavy)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - Landed Cost & Retail Discount Breakdown

    private var financialBreakdownSection: some View {
        let cur = item.financials.currency

        return VStack(alignment: .leading, spacing: 8) {
            Text("ACQUISITION & LANDED COST LEDGER")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            VStack(spacing: 7) {
                ledgerKeyValue("Purchase Price", cur.formatMinor(item.financials.priceMinor))

                if let retail = item.financials.retailPriceMinor {
                    ledgerKeyValue("Original Retail MSRP", cur.formatMinor(retail))
                }
                if let savings = item.retailSavingsMinor {
                    ledgerKeyValue("Verified Retail Savings", "−\(cur.formatMinor(savings))", highlight: palette.statusEmerald)
                }
                if let ship = item.financials.shippingMinor, ship > 0 {
                    ledgerKeyValue("Courier / Shipping", cur.formatMinor(ship))
                }
                if let duty = item.financials.dutyUsdMinor, duty > 0 {
                    ledgerKeyValue("Customs & Import Duty (USD)", CurrencyCode.usd.formatMinor(duty))
                }

                Divider().overlay(palette.borderHairline)

                ledgerKeyValue(
                    "Total Landed Cost",
                    cur.formatMinor(item.effectiveLandedMinor ?? item.financials.priceMinor),
                    isBold: true
                )
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    private func ledgerKeyValue(_ key: String, _ value: String, highlight: Color? = nil, isBold: Bool = false) -> some View {
        HStack {
            Text(key)
                .font(isBold ? AtelierTypography.bodySemibold : AtelierTypography.caption)
                .foregroundStyle(isBold ? palette.inkPrimary : palette.inkSecondary)
            Spacer()
            Text(value)
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(highlight ?? palette.inkPrimary)
        }
    }

    // MARK: - Shipment Provenance & Sartorial Notes

    private var hasProvenanceOrNotes: Bool {
        !item.shipment.orderRef.isEmpty
            || !item.shipment.tracking.isEmpty
            || !item.notes.isEmpty
    }

    private var provenanceAndNotesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PROVENANCE & NOTES")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            VStack(alignment: .leading, spacing: 8) {
                if !item.shipment.orderRef.isEmpty || !item.shipment.tracking.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.shipment.orderRef.isEmpty ? "Tracked Shipment" : item.shipment.orderRef)
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            if !item.shipment.tracking.isEmpty {
                                Text("\(item.shipment.carrier.isEmpty ? "Carrier" : item.shipment.carrier) · \(item.shipment.tracking)")
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(palette.inkSecondary)
                            }
                        }

                        Spacer()

                        if !item.shipment.tracking.isEmpty {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.shipment.tracking, forType: .string)
                                store.presentToast("Tracking number copied")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.inkSecondary)
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                            .help("Copy tracking number")
                        }

                        if let url = item.resolvedTrackingURL {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label("Track", systemImage: "arrow.up.right.square")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.accentNavy)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !item.notes.isEmpty {
                    Text(item.notes)
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - Phase 4.3: Cryptographic BLAKE3 Merkle Provenance & Touch ID Ed25519 Verification Card

    private var cryptographicProvenanceSection: some View {
        let proof = store.liveItemProvenanceProof(for: item.id)
        let isVerified = proof?.verified == true
        let leafCount = proof?.leafHashes.count ?? 0
        let rootHex = proof?.merkleRootBlake3 ?? "unavailable"

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CRYPTOGRAPHIC PROVENANCE & MERKLE PROOF")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: isVerified ? "checkmark.seal.fill" : "lock.shield")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(isVerified ? "Ed25519 Verified" : "\(leafCount) Merkle Lea\(leafCount == 1 ? "f" : "ves")")
                        .font(AtelierTypography.microBadge)
                }
                .foregroundStyle(isVerified ? palette.statusEmerald : palette.accentNavy)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill((isVerified ? palette.statusEmerald : palette.accentNavy).opacity(0.14))
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("BLAKE3 Merkle Root")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(rootHex, forType: .string)
                            store.presentToast("Copied BLAKE3 Merkle root")
                        } label: {
                            Label("Copy Root", systemImage: "doc.on.doc")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.accentNavy)
                        }
                        .buttonStyle(.plain)
                    }

                    Text(rootHex)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))
                }

                if let proof, !proof.leafHashes.isEmpty {
                    DisclosureGroup(isExpanded: $isMerkleLeavesExpanded) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(proof.leafHashes.enumerated()), id: \.offset) { idx, leaf in
                                HStack(spacing: 6) {
                                    Text("#\(idx + 1)")
                                        .font(AtelierTypography.monoSmall)
                                        .foregroundStyle(palette.inkTertiary)
                                        .frame(width: 24, alignment: .leading)
                                    Text(leaf)
                                        .font(AtelierTypography.monoSmall)
                                        .foregroundStyle(palette.inkSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        Text("Inspect \(proof.leafHashes.count) Content-Addressed Merkle Lea\(proof.leafHashes.count == 1 ? "f" : "ves")")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                    }
                }

                if let pubKey = proof?.signerPublicKeyHex, !pubKey.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Image(systemName: isVerified ? "checkmark.shield.fill" : "signature")
                                .font(.system(size: 11))
                                .foregroundStyle(isVerified ? palette.statusEmerald : palette.accentLeather)
                            Text(isVerified ? "Touch ID Ed25519 Signature Verified (32-Byte Root)" : "Ed25519 Provenance Signature Attached")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(isVerified ? palette.statusEmerald : palette.inkPrimary)
                            Spacer()
                            if let signedMs = proof?.signedAtMs {
                                Text(AtelierStore.formattedTodayLabel(from: signedMs))
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(palette.inkTertiary)
                            }
                        }

                        Text("PubKey: \(pubKey.prefix(16))…\(pubKey.suffix(12))")
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.inkSecondary)
                            .textSelection(.enabled)

                        if let sig = proof?.signatureEd25519Hex, !sig.isEmpty {
                            Text("Sig: \(sig.prefix(20))…\(sig.suffix(12))")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(palette.inkTertiary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill((isVerified ? palette.statusEmerald : palette.accentLeather).opacity(0.10))
                    )
                }

                if let err = provenanceErrorMessage {
                    Text(err)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.dangerCrimson)
                }

                HStack(spacing: 8) {
                    Button {
                        runTouchIdProvenanceSigning()
                    } label: {
                        HStack(spacing: 6) {
                            if isSigningProvenance {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "touchid")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(isVerified ? "Re-Sign & Verify with Touch ID" : "Sign & Verify with Touch ID")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isVerified ? palette.statusEmerald : palette.accentNavy)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSigningProvenance || proof == nil)

                    Spacer()
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isVerified ? palette.statusEmerald.opacity(0.45) : palette.borderHairline, lineWidth: 1)
            )
        }
    }

    private func runTouchIdProvenanceSigning() {
        isSigningProvenance = true
        provenanceErrorMessage = nil
        let targetItem = item

        Task { @MainActor in
            do {
                _ = try await store.signAndVerifyItemProvenanceWithTouchId(for: targetItem)
                isSigningProvenance = false
            } catch let enclaveErr as TouchIdProvenanceError {
                isSigningProvenance = false
                if case .cancelledByUser = enclaveErr {
                    return
                }
                provenanceErrorMessage = enclaveErr.localizedDescription
            } catch {
                isSigningProvenance = false
                provenanceErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - 3D Heritage Turntable & RealityKit Object Capture

    private var heritageTurntableSection: some View {
        let resolvedModelURL = item.turntable3DAsset.flatMap { store.resolveTurntable3DModelURL(for: $0) }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("3D HERITAGE TURNTABLE & PHOTOGRAMMETRY")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                if photogrammetry.isSupportedOnHost {
                    Text("Object Capture Ready")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.statusEmerald)
                }
            }

            if let modelURL = resolvedModelURL {
                HeritageTurntable3DView(
                    modelURL: modelURL,
                    garmentTitle: item.name,
                    initialPreset: .goldenHour
                )
                .frame(height: 285)

                HStack(spacing: 8) {
                    Button {
                        pickDirect3DModelFile()
                    } label: {
                        Label("Replace .usdz Model…", systemImage: "cube")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)

                    Button {
                        pickOrbitCaptureFolder()
                    } label: {
                        Label("Rebuild from Orbit Photos…", systemImage: "camera.metering.multispot")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.accentNavy)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .disabled(photogrammetry.isReconstructing)

                    Spacer()
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.accentNavy.opacity(0.12))
                                .frame(width: 38, height: 38)
                            Image(systemName: "cube.transparent.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.accentNavy)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Interactive 360° Showroom Turntable")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("Import a .usdz/.obj model or reconstruct from 30–60 orbit photos under Daylight, Golden Hour, or Evening Tungsten lighting.")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if photogrammetry.isReconstructing {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(photogrammetry.statusMessage)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                Spacer()
                                Text(String(format: "%.0f%%", min(max(photogrammetry.progress, 0), 1) * 100))
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(palette.accentNavy)
                            }
                            ProgressView(value: min(max(photogrammetry.progress, 0.0), 1.0))
                                .tint(palette.accentNavy)
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            pickDirect3DModelFile()
                        } label: {
                            Label("Import .usdz / 3D Model…", systemImage: "cube.fill")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6.5)
                                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(photogrammetry.isReconstructing)

                        Button {
                            pickOrbitCaptureFolder()
                        } label: {
                            Label("Reconstruct Orbit Folder…", systemImage: "view.3d")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6.5)
                                .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
                        }
                        .buttonStyle(.plain)
                        .disabled(photogrammetry.isReconstructing)
                    }
                }
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
        }
    }

    private func pickDirect3DModelFile() {
        let panel = NSOpenPanel()
        panel.title = "Import 3D Heritage Turntable Asset (.usdz, .obj, .scn)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var allowed: [UTType] = [.usdz, .sceneKitScene]
        if let objType = UTType(filenameExtension: "obj") { allowed.append(objType) }
        if let daeType = UTType(filenameExtension: "dae") { allowed.append(daeType) }
        panel.allowedContentTypes = allowed
        if panel.runModal() == .OK, let url = panel.url {
            if url.pathExtension.lowercased() == "usdz" {
                store.attachTurntable3DModel(to: item.id, usdzFileURL: url)
            } else {
                Task { @MainActor in
                    await store.reconstructAndAttachTurntable3D(to: item.id, inputURL: url)
                }
            }
        }
    }

    private func pickOrbitCaptureFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Orbit Capture Folder (30–60 Photos) or Turntable Video (.mov)"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { @MainActor in
                await store.reconstructAndAttachTurntable3D(to: item.id, inputURL: url)
            }
        }
    }

    // MARK: - Sticky Bottom Action Bar

    private var drawerFooterBar: some View {
        HStack(spacing: 6) {
            Button {
                store.logWear(for: item.id, weather: .clear)
            } label: {
                Label("Log Wear", systemImage: "plus")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.inkPrimary)
                    )
            }
            .buttonStyle(.plain)

            Menu {
                ForEach(WeatherExposure.allOrder, id: \.self) { weather in
                    Button {
                        store.logWear(for: item.id, weather: weather)
                    } label: {
                        Label("Log Wear (\(weather.displayLabel))", systemImage: weather.sfSymbol)
                    }
                }
            } label: {
                Image(systemName: "cloud.rain")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 30, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Log wear with weather exposure (triggers wet-leather conditioning telemetry)")

            if item.wearCount > 0 {
                Button {
                    store.decrementWear(for: item.id)
                } label: {
                    Text("−1 Wear")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button {
                store.activeEditorMode = .edit(item)
            } label: {
                Label("Edit", systemImage: "pencil")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                store.deleteItem(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.dangerCrimson)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.dangerCrimson.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .help("Remove piece from wardrobe")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}
