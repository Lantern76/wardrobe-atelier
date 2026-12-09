import SwiftUI
import AppKit
import Vision
import ImageIO
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Sub-Pixel Chrono-Patina Photo Alignment Coordinator

public struct ChronoPatinaAlignedCapture: Sendable, Equatable {
    public let alignedFileURL: URL
    public let homographyDx: Float
    public let homographyDy: Float
    public let homographyRotationRad: Float
    public let wasPreWarpedToReference: Bool

    public init(
        alignedFileURL: URL,
        homographyDx: Float = 0.0,
        homographyDy: Float = 0.0,
        homographyRotationRad: Float = 0.0,
        wasPreWarpedToReference: Bool = false
    ) {
        self.alignedFileURL = alignedFileURL
        self.homographyDx = homographyDx
        self.homographyDy = homographyDy
        self.homographyRotationRad = homographyRotationRad
        self.wasPreWarpedToReference = wasPreWarpedToReference
    }
}

/// Coordinates automatic patina condition photo registration via `PatinaAlignmentEngine.align(candidateURL:toReferenceURL:)`
/// with a built-in Tier-0 Apple Vision translational fallback.
public enum ChronoPatinaAlignmentBridge {
    public static func align(
        candidateURL: URL,
        toReferenceURL referenceURL: URL
    ) async -> ChronoPatinaAlignedCapture {
        if let registered = try? await PatinaAlignmentEngine.align(
            candidateURL: candidateURL,
            toReferenceURL: referenceURL
        ) {
            return ChronoPatinaAlignedCapture(
                alignedFileURL: registered.alignedPngURL,
                homographyDx: registered.dx,
                homographyDy: registered.dy,
                homographyRotationRad: registered.rotationRad,
                wasPreWarpedToReference: true
            )
        }

        return await Task.detached(priority: .userInitiated) {
            alignWithNativeVision(candidateURL: candidateURL, referenceURL: referenceURL)
        }.value
    }

    private static func alignWithNativeVision(
        candidateURL: URL,
        referenceURL: URL
    ) -> ChronoPatinaAlignedCapture {
        guard FileManager.default.fileExists(atPath: candidateURL.path),
              FileManager.default.fileExists(atPath: referenceURL.path),
              let refCG = loadNormalizedCGImage(at: referenceURL, maxPixelSize: 2048),
              let candCG = loadNormalizedCGImage(at: candidateURL, maxPixelSize: 2048) else {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }

        let refW = max(refCG.width, 1)
        let refH = max(refCG.height, 1)

        // First normalize candidate to reference dimensions in a temporary buffer so Vision registration
        // measures pure pixel translation in identical coordinate dimensions.
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB) else {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let scaleCtx = CGContext(
            data: nil,
            width: refW,
            height: refH,
            bitsPerComponent: 8,
            bytesPerRow: refW * 4,
            space: srgb,
            bitmapInfo: bitmapInfo
        ) else {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }
        scaleCtx.interpolationQuality = .high
        scaleCtx.draw(candCG, in: CGRect(x: 0, y: 0, width: refW, height: refH))
        guard let scaledCandCG = scaleCtx.makeImage() else {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }

        var txPixels: CGFloat = 0.0
        var tyPixels: CGFloat = 0.0

        do {
            let request = VNTranslationalImageRegistrationRequest(targetedCGImage: scaledCandCG)
            let handler = VNImageRequestHandler(cgImage: refCG, options: [:])
            try handler.perform([request])
            if let observation = request.results?.first {
                let transform = observation.alignmentTransform
                // Clamp extreme spurious shifts (> 35% of frame) to preserve image integrity
                let maxShiftX = CGFloat(refW) * 0.35
                let maxShiftY = CGFloat(refH) * 0.35
                if abs(transform.tx) <= maxShiftX && abs(transform.ty) <= maxShiftY {
                    txPixels = transform.tx
                    tyPixels = transform.ty
                }
            }
        } catch {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }

        // Render pre-warped aligned PNG into temporary directory for vault ingestion
        guard let warpCtx = CGContext(
            data: nil,
            width: refW,
            height: refH,
            bitsPerComponent: 8,
            bytesPerRow: refW * 4,
            space: srgb,
            bitmapInfo: bitmapInfo
        ) else {
            let normDx = Float(txPixels) / Float(refW)
            let normDy = Float(-tyPixels) / Float(refH)
            return ChronoPatinaAlignedCapture(
                alignedFileURL: candidateURL,
                homographyDx: normDx,
                homographyDy: normDy,
                homographyRotationRad: 0.0,
                wasPreWarpedToReference: false
            )
        }

        warpCtx.interpolationQuality = .high
        // Bleed reference edge slightly underneath so small alignment shifts leave zero black borders
        warpCtx.draw(scaledCandCG, in: CGRect(x: 0, y: 0, width: refW, height: refH))
        warpCtx.draw(scaledCandCG, in: CGRect(x: txPixels, y: tyPixels, width: CGFloat(refW), height: CGFloat(refH)))

        guard let warpedCG = warpCtx.makeImage() else {
            return ChronoPatinaAlignedCapture(alignedFileURL: candidateURL)
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WardrobeAtelierPatinaAlign", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let outURL = tempDir.appendingPathComponent("patina-aligned-\(UUID().uuidString).png")

        if let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, warpedCG, nil)
            if CGImageDestinationFinalize(dest) {
                return ChronoPatinaAlignedCapture(
                    alignedFileURL: outURL,
                    homographyDx: 0.0,
                    homographyDy: 0.0,
                    homographyRotationRad: 0.0,
                    wasPreWarpedToReference: true
                )
            }
        }

        return ChronoPatinaAlignedCapture(
            alignedFileURL: candidateURL,
            homographyDx: Float(txPixels) / Float(refW),
            homographyDy: Float(-tyPixels) / Float(refH),
            homographyRotationRad: 0.0,
            wasPreWarpedToReference: false
        )
    }

    private static func loadNormalizedCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(256, maxPixelSize)
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

// MARK: - Chrono-Patina Timeline, 120fps Brass-Divider Curtain & CIELAB ΔE2000 Heatmap View

public struct ChronoPatinaSectionView: View {
    public let item: ItemRecord
    @ObservedObject public var store: AtelierStore

    @Environment(\.atelierPalette) private var palette

    @State private var selectedHashA: String? = nil
    @State private var selectedHashB: String? = nil
    @State private var imageA: NSImage? = nil
    @State private var imageB: NSImage? = nil

    // 120fps Brass-Divider Patina Curtain position clamped strictly to [0.03, 0.97]
    @State private var curtainFraction: CGFloat = 0.50
    @State private var lastDetentSide: Int = 0
    @State private var didPushResizeCursor: Bool = false

    // CIELAB ΔE2000 Burnish & Fade Heatmap State
    @State private var isHeatmapEnabled: Bool = false
    @State private var heatmapBlendIntensity: Double = 0.88
    @State private var deltaEResult: PatinaDeltaEResult? = nil
    @State private var isComputingDeltaE: Bool = false

    // Patina Ingestion State
    @State private var isPatinaImporterPresented: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var isAligningCapture: Bool = false

    public init(item: ItemRecord, store: AtelierStore) {
        self.item = item
        self._store = ObservedObject(wrappedValue: store)
    }

    private var liveItem: ItemRecord {
        store.items.first(where: { $0.id == item.id }) ?? item
    }

    /// Chronologically ordered archival photo timeline (`Primary` + all `Patina` assets, with cutout fallback).
    private var timelineAssets: [MediaAsset] {
        let current = liveItem
        let primaryAndPatina = current.media.filter { $0.role == .primary || $0.role == .patina }
        let source = primaryAndPatina.isEmpty
            ? current.media.filter { $0.role == .cutout }
            : primaryAndPatina

        return source.sorted { lhs, rhs in
            if lhs.capturedAtMs != rhs.capturedAtMs {
                return lhs.capturedAtMs < rhs.capturedAtMs
            }
            if lhs.role != rhs.role {
                return lhs.role == .primary
            }
            return lhs.blake3Hash < rhs.blake3Hash
        }
    }

    private var resolvedAssetA: MediaAsset? {
        let assets = timelineAssets
        guard !assets.isEmpty else { return nil }
        if let hashA = selectedHashA, let match = assets.first(where: { $0.blake3Hash == hashA }) {
            return match
        }
        return assets.first
    }

    private var resolvedAssetB: MediaAsset? {
        let assets = timelineAssets
        guard assets.count >= 2 else { return assets.last }
        if let hashB = selectedHashB,
           let match = assets.first(where: { $0.blake3Hash == hashB }),
           match.blake3Hash != resolvedAssetA?.blake3Hash {
            return match
        }
        if let last = assets.last, last.blake3Hash != resolvedAssetA?.blake3Hash {
            return last
        }
        return assets.first(where: { $0.blake3Hash != resolvedAssetA?.blake3Hash }) ?? assets.last
    }

    private var comparisonPairIdentity: String {
        let a = resolvedAssetA?.blake3Hash ?? "noneA"
        let b = resolvedAssetB?.blake3Hash ?? "noneB"
        return "\(liveItem.id)-\(a)-\(b)-\(String(format: "%.2f", heatmapBlendIntensity))"
    }

    public var body: some View {
        let assets = timelineAssets

        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(assetCount: assets.count)

            if isAligningCapture {
                alignmentProgressBanner
            }

            if assets.isEmpty {
                emptyPatinaDropPlaten
            } else {
                timelineFilmstrip(assets: assets)

                if assets.count >= 2, let assetA = resolvedAssetA, let assetB = resolvedAssetB {
                    dateComparisonSelectorBar(assets: assets, assetA: assetA, assetB: assetB)
                    brassCurtainComparisonStage(assetA: assetA, assetB: assetB)
                    deltaEHeatmapControlCard
                } else if let soleAsset = assets.first {
                    singleBaselinePromptCard(baseline: soleAsset)
                }
            }
        }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isDropTargeted) { providers in
            handleDroppedPatinaProviders(providers)
        }
        .fileImporter(
            isPresented: $isPatinaImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { @MainActor in
                    await ingestAlignedPatinaPhoto(from: url)
                }
            }
        }
        .onAppear {
            synchronizeDefaultSelection()
        }
        .onChange(of: liveItem.media.count) { _, _ in
            synchronizeDefaultSelection()
        }
        .task(id: comparisonPairIdentity) {
            await loadComparisonImagesAndComputeDeltaE()
        }
        .onDisappear {
            popResizeCursorIfNeeded()
        }
    }

    // MARK: - Section Header & Add Patina Button

    private func sectionHeader(assetCount: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("CHRONO-PATINA ARCHIVE & ΔE₂₀₀₀ THERMAL LEDGER")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Text(
                    assetCount >= 2
                        ? "\(assetCount) timestamped plates · Drag brass curtain to inspect grain evolution"
                        : "Capture periodic condition photos to track leather burnish & indigo fade"
                )
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkTertiary)
            }

            Spacer(minLength: 6)

            Button {
                isPatinaImporterPresented = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.accentLeather)
                    Text("Add Patina / Condition Photo…")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(palette.surfaceInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isDropTargeted ? palette.accentLeather : palette.borderStrong, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var alignmentProgressBanner: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Aligning garment silhouette against baseline & indexing BLAKE3 mipmaps…")
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.accentLeather)
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.accentLeather.opacity(palette.isDark ? 0.16 : 0.09))
        )
    }

    // MARK: - Empty & Single-Baseline States

    private var emptyPatinaDropPlaten: some View {
        let swatchColor = OklchColorEngine.color(from: liveItem.material.oklchPrimary)

        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(swatchColor)
                    .frame(width: 50, height: 50)
                    .atelierMaterialSwatch(
                        fabricType: liveItem.material.fabricType,
                        sheen: liveItem.material.sheen,
                        roughness: liveItem.material.roughness
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.65), lineWidth: 1.2)
                    )

                Image(systemName: "photo.stack")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(liveItem.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
            }

            Text("Drop Baseline & Patina Photographs Here")
                .font(AtelierTypography.bodySemibold)
                .foregroundStyle(palette.inkPrimary)

            Text("Add at least two dated photographs of \(liveItem.name) to unlock the 120fps Brass-Divider Patina Curtain and pixel-accurate CIELAB ΔE₂₀₀₀ burnish heatmap.")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            Button {
                isPatinaImporterPresented = true
            } label: {
                Label("Add Patina / Condition Photo…", systemImage: "plus.viewfinder")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.accentLeather)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isDropTargeted ? palette.accentLeather.opacity(0.10) : palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? palette.accentLeather : palette.borderHairline,
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 1.0, dash: [5, 4])
                )
        )
    }

    private func singleBaselinePromptCard(baseline: MediaAsset) -> some View {
        HStack(spacing: 12) {
            if let img = imageA {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Baseline Plate Recorded (\(Self.formattedCaptureDate(baseline.capturedAtMs)))")
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(palette.inkPrimary)

                Text("Add or drop a follow-up condition photo to auto-align against this baseline and inspect patina evolution.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isDropTargeted ? palette.accentLeather.opacity(0.10) : palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isDropTargeted ? palette.accentLeather : palette.borderHairline, lineWidth: 1)
        )
    }

    // MARK: - Timestamped Archival Photo Filmstrip

    private func timelineFilmstrip(assets: [MediaAsset]) -> some View {
        let hashA = resolvedAssetA?.blake3Hash
        let hashB = resolvedAssetB?.blake3Hash

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(assets.enumerated()), id: \.element.blake3Hash) { idx, asset in
                    let isA = asset.blake3Hash == hashA
                    let isB = assets.count >= 2 && asset.blake3Hash == hashB

                    PatinaTimelineThumbCard(
                        store: store,
                        asset: asset,
                        roleLabel: Self.plateTitle(for: asset, index: idx),
                        dateLabel: Self.formattedCaptureDate(asset.capturedAtMs),
                        isSelectedA: isA,
                        isSelectedB: isB,
                        onSelectAsA: {
                            selectedHashA = asset.blake3Hash
                            if selectedHashB == asset.blake3Hash {
                                selectedHashB = assets.last(where: { $0.blake3Hash != asset.blake3Hash })?.blake3Hash
                            }
                        },
                        onSelectAsB: {
                            if assets.count >= 2 {
                                selectedHashB = asset.blake3Hash
                                if selectedHashA == asset.blake3Hash {
                                    selectedHashA = assets.first(where: { $0.blake3Hash != asset.blake3Hash })?.blake3Hash
                                }
                            }
                        }
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Date A vs Date B Comparison Selector Bar

    private func dateComparisonSelectorBar(
        assets: [MediaAsset],
        assetA: MediaAsset,
        assetB: MediaAsset
    ) -> some View {
        let deltaDays = abs(assetB.capturedAtMs - assetA.capturedAtMs) / 86_400_000

        return HStack(spacing: 8) {
            Menu {
                ForEach(Array(assets.enumerated()), id: \.element.blake3Hash) { idx, candidate in
                    Button {
                        selectedHashA = candidate.blake3Hash
                        if candidate.blake3Hash == resolvedAssetB?.blake3Hash {
                            selectedHashB = assets.last(where: { $0.blake3Hash != candidate.blake3Hash })?.blake3Hash
                        }
                    } label: {
                        Text("A · \(Self.plateTitle(for: candidate, index: idx)) (\(Self.formattedCaptureDate(candidate.capturedAtMs)))")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text("A")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(Color.white)
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(palette.accentNavy))

                    Text(Self.formattedCaptureDate(assetA.capturedAtMs))
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.inkTertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)

            Button {
                let oldA = assetA.blake3Hash
                let oldB = assetB.blake3Hash
                selectedHashA = oldB
                selectedHashB = oldA
                AtelierHaptics.drawerTransition()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Swap Photo A and Photo B")

            Menu {
                ForEach(Array(assets.enumerated()), id: \.element.blake3Hash) { idx, candidate in
                    Button {
                        selectedHashB = candidate.blake3Hash
                        if candidate.blake3Hash == resolvedAssetA?.blake3Hash {
                            selectedHashA = assets.first(where: { $0.blake3Hash != candidate.blake3Hash })?.blake3Hash
                        }
                    } label: {
                        Text("B · \(Self.plateTitle(for: candidate, index: idx)) (\(Self.formattedCaptureDate(candidate.capturedAtMs)))")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text("B")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(Color.white)
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(palette.accentLeather))

                    Text(Self.formattedCaptureDate(assetB.capturedAtMs))
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.inkTertiary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)

            Spacer(minLength: 4)

            if abs(assetB.homographyDx) > 0.05 || abs(assetB.homographyDy) > 0.05 {
                Label("Registered", systemImage: "viewfinder")
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.statusEmerald)
                    .help(String(format: "Homography aligned Δ(%.1f, %.1f) px", assetB.homographyDx, assetB.homographyDy))
            }

            Text(deltaDays == 0 ? "Same day" : "+\(deltaDays)d Δt")
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(palette.inkTertiary)
        }
    }

    // MARK: - 120fps Draggable Brass-Divider Patina Curtain

    private func brassCurtainComparisonStage(assetA: MediaAsset, assetB: MediaAsset) -> some View {
        let stageHeight: CGFloat = 272
        let referenceSwatchColor = OklchColorEngine.color(from: liveItem.material.oklchPrimary)

        return GeometryReader { geo in
            let stageW = max(geo.size.width, 64)
            let stageH = max(geo.size.height, 64)
            let clampedFraction = min(max(curtainFraction, 0.03), 0.97)
            let dividerX = stageW * clampedFraction

            ZStack(alignment: .topLeading) {
                palette.surfaceInset

                // Base Plate A (Left of Curtain — full-frame locked)
                if let imgA = imageA {
                    Image(nsImage: imgA)
                        .resizable()
                        .scaledToFill()
                        .frame(width: stageW, height: stageH)
                        .clipped()
                } else {
                    ProgressView()
                        .frame(width: stageW, height: stageH)
                }

                // Aligned Patina Plate B or Pixel-Pair CIELAB ΔE2000 Heatmap (Right of Curtain)
                Group {
                    if isHeatmapEnabled, let heatmap = deltaEResult?.heatmapNSImage {
                        Image(nsImage: heatmap)
                            .resizable()
                            .scaledToFill()
                            .frame(width: stageW, height: stageH)
                            .clipped()
                    } else if let imgB = imageB {
                        Image(nsImage: imgB)
                            .resizable()
                            .scaledToFill()
                            .frame(width: stageW, height: stageH)
                            .clipped()
                            .atelierPatinaDeltaE2000ShaderOverlay(
                                referenceColor: referenceSwatchColor,
                                intensity: Float(heatmapBlendIntensity),
                                isEnabled: isHeatmapEnabled && deltaEResult == nil
                            )
                    }
                }
                .mask(alignment: .leading) {
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: dividerX, height: stageH)
                        Color.black
                            .frame(width: max(0, stageW - dividerX), height: stageH)
                    }
                }

                // Corner Archival Plate Badges
                HStack {
                    archivalCornerTag(
                        prefix: "A",
                        label: Self.formattedCaptureDate(assetA.capturedAtMs),
                        tint: palette.accentNavy
                    )
                    Spacer()
                    archivalCornerTag(
                        prefix: isHeatmapEnabled ? "ΔE₀₀" : "B",
                        label: isHeatmapEnabled ? "CIELAB Thermal" : Self.formattedCaptureDate(assetB.capturedAtMs),
                        tint: palette.accentLeather
                    )
                }
                .padding(10)
                .allowsHitTesting(false)

                // Engraved Burnished-Brass Vertical Divider Bar & Knurled Thumb Grip
                BrassPatinaCurtainDividerBar(height: stageH)
                    .position(x: dividerX, y: stageH * 0.5)
                    .onHover { inside in
                        if inside {
                            pushResizeCursorIfNeeded()
                        } else {
                            popResizeCursorIfNeeded()
                        }
                    }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let next = min(max(value.location.x / stageW, 0.03), 0.97)
                        let newSide = next < 0.495 ? -1 : (next > 0.505 ? 1 : 0)
                        if newSide == 0 && lastDetentSide != 0 {
                            AtelierHaptics.drawerTransition()
                        }
                        lastDetentSide = newSide
                        curtainFraction = next
                    }
            )
        }
        .frame(height: stageHeight)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isDropTargeted ? palette.accentLeather : palette.borderStrong, lineWidth: 1)
        )
    }

    private func archivalCornerTag(prefix: String, label: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Text(prefix)
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(tint)
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(palette.surfaceElevated.opacity(0.90))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 0.8)
        )
    }

    // MARK: - CIELAB ΔE2000 Burnish & Fade Heatmap Control & Telemetry Readout

    private var deltaEHeatmapControlCard: some View {
        let warmBrass = Color(.displayP3, red: 0.80, green: 0.59, blue: 0.24)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        isHeatmapEnabled.toggle()
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isHeatmapEnabled ? "flame.fill" : "flame")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isHeatmapEnabled ? Color.white : palette.accentLeather)

                        Text("ΔE₂₀₀₀ Burnish & Fade Heatmap")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(isHeatmapEnabled ? Color.white : palette.inkPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isHeatmapEnabled ? palette.accentLeather : palette.surfaceElevated)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isHeatmapEnabled ? warmBrass : palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                if isComputingDeltaE && deltaEResult == nil {
                    ProgressView()
                        .controlSize(.small)
                } else if let stats = deltaEResult {
                    HStack(spacing: 6) {
                        deltaEMetricPill(
                            label: "Mean",
                            value: String(format: "%.1f", stats.meanDeltaE),
                            tint: palette.inkPrimary
                        )
                        deltaEMetricPill(
                            label: "Peak",
                            value: String(format: "%.1f", stats.peakDeltaE),
                            tint: palette.accentLeather
                        )
                    }
                }
            }

            if let stats = deltaEResult {
                HStack {
                    Text(stats.patinaCharacterization)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)

                    Spacer()

                    Text(String(format: "%.0f%% surface ≥ 3.0 ΔE₀₀ · P95 %.1f", stats.burnishedFraction * 100.0, stats.p95DeltaE))
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkSecondary)
                }
            }

            if isHeatmapEnabled {
                VStack(alignment: .leading, spacing: 6) {
                    // Museum Archival Thermal Ramp Legend (Deep Obsidian -> Burnished Amber -> Warm Brass -> Ivory Gold)
                    LinearGradient(
                        colors: [
                            Color(.displayP3, red: 0.078, green: 0.067, blue: 0.063),
                            Color(.displayP3, red: 0.494, green: 0.247, blue: 0.094),
                            Color(.displayP3, red: 0.796, green: 0.592, blue: 0.243),
                            Color(.displayP3, red: 0.980, green: 0.918, blue: 0.714)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 7)
                    .clipShape(Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                    )

                    HStack {
                        Text("0.0 ΔE₀₀ Obsidian (Unchanged)")
                        Spacer()
                        Text("8.0 Amber")
                        Spacer()
                        Text("16.0 Brass")
                        Spacer()
                        Text("24+ Ivory Gold (Peak Fade)")
                    }
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)

                    HStack(spacing: 8) {
                        Text("Overlay Opacity")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                        Slider(value: $heatmapBlendIntensity, in: 0.35...1.0)
                            .tint(palette.accentLeather)
                        Text(String(format: "%.0f%%", heatmapBlendIntensity * 100.0))
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.inkSecondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isHeatmapEnabled ? palette.accentLeather.opacity(0.42) : palette.borderHairline, lineWidth: 1)
        )
    }

    private func deltaEMetricPill(label: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text("\(label) ΔE₀₀")
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
            Text(value)
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(palette.surfaceElevated)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 0.8)
        )
    }

    // MARK: - Selection Sync, Image Loading & Pixel-Pair ΔE2000 Pipeline

    private func synchronizeDefaultSelection() {
        let assets = timelineAssets
        guard !assets.isEmpty else {
            selectedHashA = nil
            selectedHashB = nil
            return
        }
        if selectedHashA == nil || !assets.contains(where: { $0.blake3Hash == selectedHashA }) {
            selectedHashA = assets.first?.blake3Hash
        }
        if assets.count >= 2 {
            if selectedHashB == nil
                || selectedHashB == selectedHashA
                || !assets.contains(where: { $0.blake3Hash == selectedHashB }) {
                selectedHashB = assets.last(where: { $0.blake3Hash != selectedHashA })?.blake3Hash
            }
        } else {
            selectedHashB = assets.first?.blake3Hash
        }
    }

    private func loadComparisonImagesAndComputeDeltaE() async {
        guard let assetA = resolvedAssetA else {
            imageA = nil
            imageB = nil
            deltaEResult = nil
            return
        }

        async let loadedA = loadPatinaPlateImage(for: assetA, preferredWidthPx: 1280)
        if timelineAssets.count >= 2, let assetB = resolvedAssetB {
            async let loadedB = loadPatinaPlateImage(for: assetB, preferredWidthPx: 1280)
            let (nsA, nsB) = await (loadedA, loadedB)
            guard !Task.isCancelled else { return }
            self.imageA = nsA
            self.imageB = nsB

            guard let cgA = nsA?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let cgB = nsB?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                self.deltaEResult = nil
                return
            }

            struct SendableCGImagePair: @unchecked Sendable {
                let baseline: CGImage
                let patina: CGImage
            }

            self.isComputingDeltaE = true
            let blend = Float(heatmapBlendIntensity)
            let pair = SendableCGImagePair(baseline: cgA, patina: cgB)

            let computed = await Task.detached(priority: .userInitiated) {
                PatinaDeltaERenderer.renderHeatmap(
                    baseline: pair.baseline,
                    patina: pair.patina,
                    blendIntensity: blend,
                    maxDimension: 520
                )
            }.value

            guard !Task.isCancelled else { return }
            self.deltaEResult = computed
            self.isComputingDeltaE = false
        } else {
            let nsA = await loadedA
            guard !Task.isCancelled else { return }
            self.imageA = nsA
            self.imageB = nil
            self.deltaEResult = nil
        }
    }

    /// Loads original/mipmap photograph for patina surface grain comparison (preferring full natural surface
    /// pixels for `.patina` and `.primary` plates before cutout fallback).
    private func loadPatinaPlateImage(for asset: MediaAsset, preferredWidthPx: UInt32) async -> NSImage? {
        if let fileURL = resolveOriginalDiskURL(for: asset) {
            let cacheKey = "patina-orig-\(asset.blake3Hash)@\(preferredWidthPx)"
            if let decoded = await AtelierMipmapImageCache.shared.decodeImageOffMainThread(
                filePath: fileURL.path,
                cacheKey: cacheKey,
                maxPixelSize: Int(preferredWidthPx)
            ) {
                return decoded
            }
        }
        return await store.loadThumbnail(for: asset, preferredWidthPx: preferredWidthPx)
    }

    private func resolveOriginalDiskURL(for asset: MediaAsset) -> URL? {
        if let engine = store.engine,
           let resolved = try? engine.resolveBlobPath(blake3Hash: asset.blake3Hash, preferredWidthPx: 2048),
           FileManager.default.fileExists(atPath: resolved) {
            return URL(fileURLWithPath: resolved)
        }
        if !asset.originalPath.isEmpty {
            let path = asset.originalPath.hasPrefix("/")
                ? asset.originalPath
                : store.vaultRootURL.appendingPathComponent(asset.originalPath).path
            if FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        if let largestMip = asset.mipmaps.max(by: { $0.widthPx < $1.widthPx }) {
            let path = largestMip.relativePath.hasPrefix("/")
                ? largestMip.relativePath
                : store.vaultRootURL.appendingPathComponent(largestMip.relativePath).path
            if FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    // MARK: - Drag-and-Drop & Aligned Vault Ingestion (`MediaRole.patina`)

    private func handleDroppedPatinaProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { rawItem, _ in
                let fileURL: URL?
                if let data = rawItem as? Data {
                    fileURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = rawItem as? URL {
                    fileURL = url
                } else if let nsurl = rawItem as? NSURL {
                    fileURL = nsurl as URL
                } else {
                    fileURL = nil
                }
                if let url = fileURL {
                    Task { @MainActor in
                        await ingestAlignedPatinaPhoto(from: url)
                    }
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data = data,
                      let nsImage = NSImage(data: data),
                      let tiff = nsImage.tiffRepresentation,
                      let bitmap = NSBitmapImageRep(data: tiff),
                      let pngData = bitmap.representation(using: .png, properties: [:]) else {
                    return
                }
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("atelier-patina-drop-\(UUID().uuidString).png")
                if (try? pngData.write(to: tempURL, options: .atomic)) != nil {
                    Task { @MainActor in
                        await ingestAlignedPatinaPhoto(from: tempURL)
                    }
                }
            }
            return true
        }

        return false
    }

    private func ingestAlignedPatinaPhoto(from candidateURL: URL) async {
        let didScope = candidateURL.startAccessingSecurityScopedResource()
        defer {
            if didScope {
                candidateURL.stopAccessingSecurityScopedResource()
            }
        }

        isAligningCapture = true
        defer { isAligningCapture = false }

        var urlToIngest = candidateURL
        var dx: Float = 0.0
        var dy: Float = 0.0
        var rot: Float = 0.0

        // Automatically align candidate condition photo against the garment's baseline photograph
        if let baselineAsset = timelineAssets.first,
           let referenceURL = resolveOriginalDiskURL(for: baselineAsset) {
            let aligned = await ChronoPatinaAlignmentBridge.align(
                candidateURL: candidateURL,
                toReferenceURL: referenceURL
            )
            urlToIngest = aligned.alignedFileURL
            dx = aligned.homographyDx
            dy = aligned.homographyDy
            rot = aligned.homographyRotationRad
        }

        do {
            var ingestedAsset = try store.ingestMedia(from: urlToIngest, role: .patina)
            ingestedAsset.homographyDx = dx
            ingestedAsset.homographyDy = dy
            ingestedAsset.homographyRotationRad = rot

            var updatedRecord = liveItem
            updatedRecord.media.append(ingestedAsset)
            updatedRecord.updatedAtMs = AtelierStore.currentTimestampMs()

            if let engine = store.engine {
                _ = try engine.upsertItem(item: updatedRecord)
                store.reloadAllVaultState()
            } else {
                store.saveItem(updatedRecord, isNew: false)
            }

            if let firstBaseline = timelineAssets.first {
                selectedHashA = firstBaseline.blake3Hash
            }
            selectedHashB = ingestedAsset.blake3Hash

            AtelierHaptics.careTaskCompleted()
            store.presentToast("Added aligned patina plate to \"\(updatedRecord.name)\"")
        } catch {
            store.presentToast("Patina photo ingestion failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Cursor & Formatting Helpers

    private func pushResizeCursorIfNeeded() {
        guard !didPushResizeCursor else { return }
        NSCursor.resizeLeftRight.push()
        didPushResizeCursor = true
    }

    private func popResizeCursorIfNeeded() {
        guard didPushResizeCursor else { return }
        NSCursor.pop()
        didPushResizeCursor = false
    }

    private static func plateTitle(for asset: MediaAsset, index: Int) -> String {
        if index == 0 || asset.role == .primary {
            return "Baseline"
        }
        return "Patina #\(index)"
    }

    private static func formattedCaptureDate(_ timestampMs: Int64) -> String {
        guard timestampMs > 0 else { return "Undated" }
        return AtelierStore.formattedTodayLabel(from: timestampMs)
    }
}

// MARK: - Engraved Burnished-Brass Vertical Divider Bar & Knurled Thumb Handle

private struct BrassPatinaCurtainDividerBar: View {
    let height: CGFloat

    var body: some View {
        let highlightGold = Color(.displayP3, red: 0.96, green: 0.86, blue: 0.58)
        let antiqueBrass  = Color(.displayP3, red: 0.76, green: 0.56, blue: 0.22)
        let deepBronze    = Color(.displayP3, red: 0.43, green: 0.29, blue: 0.10)

        ZStack {
            // Vertical Engraved Burnished-Brass Curtain Bar
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [highlightGold, antiqueBrass, deepBronze, antiqueBrass],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 2.6, height: height)
                .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 0)

            // Machined Knurled Brass Thumb Grip
            ZStack {
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [highlightGold, antiqueBrass, deepBronze],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 52)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(highlightGold.opacity(0.85), lineWidth: 1.0)
                    )
                    .shadow(color: Color.black.opacity(0.38), radius: 6, x: 0, y: 2)

                VStack(spacing: 3.5) {
                    // Knurling Grooves
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(deepBronze.opacity(0.72))
                            .frame(width: 12, height: 1.2)
                    }

                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 7.5, weight: .black))
                    .foregroundStyle(Color(.displayP3, red: 0.24, green: 0.15, blue: 0.04))

                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(deepBronze.opacity(0.72))
                            .frame(width: 12, height: 1.2)
                    }
                }
            }
        }
        .frame(width: 34, height: height)
        .contentShape(Rectangle())
    }
}

// MARK: - Filmstrip Thumbnail Card

private struct PatinaTimelineThumbCard: View {
    let store: AtelierStore
    let asset: MediaAsset
    let roleLabel: String
    let dateLabel: String
    let isSelectedA: Bool
    let isSelectedB: Bool
    let onSelectAsA: () -> Void
    let onSelectAsB: () -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var thumbImage: NSImage? = nil

    var body: some View {
        Button {
            if !isSelectedA && !isSelectedB {
                onSelectAsB()
            } else if isSelectedA {
                onSelectAsB()
            }
            AtelierHaptics.drawerTransition()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let img = thumbImage {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                        } else {
                            palette.surfaceInset
                        }
                    }
                    .frame(width: 84, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    HStack(spacing: 3) {
                        if isSelectedA {
                            Text("A")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(Color.white)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(palette.accentNavy))
                        }
                        if isSelectedB {
                            Text("B")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(Color.white)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(palette.accentLeather))
                        }
                    }
                    .padding(4)
                }

                Text(roleLabel)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Text(dateLabel)
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)
                    .lineLimit(1)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((isSelectedA || isSelectedB) ? palette.surfaceElevated : palette.surfaceInset)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isSelectedB ? palette.accentLeather : (isSelectedA ? palette.accentNavy : palette.borderHairline),
                        lineWidth: (isSelectedA || isSelectedB) ? 1.3 : 1.0
                    )
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Set as Plate A (Baseline)", action: onSelectAsA)
            Button("Set as Plate B (Patina)", action: onSelectAsB)
        }
        .task(id: asset.blake3Hash) {
            thumbImage = await store.loadThumbnail(for: asset, preferredWidthPx: 240)
        }
    }
}
