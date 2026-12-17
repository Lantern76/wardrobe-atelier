import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Sub-Modes & Geometry Preferences for Spatial Blueprint & Vernier Stages

private enum CraftFitSubMode: String, CaseIterable, Identifiable, Sendable {
    case constructionPins = "Construction & Work-Order Pins"
    case vernierFit = "Vernier Fit Tolerance"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .constructionPins: return "scope"
        case .vernierFit: return "ruler"
        }
    }
}

private struct BlueprintPlaneFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let candidate = nextValue()
        if candidate.width > 1 && candidate.height > 1 {
            value = candidate
        }
    }
}

private struct BlueprintPinCardFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        for (pinId, rect) in nextValue() where rect.width > 1 && rect.height > 1 {
            value[pinId] = rect
        }
    }
}

// MARK: - Full-Stage 3-Chapter Z-Axis Spatial Garment Dossier

public struct SpatialGarmentDossierView: View {
    @ObservedObject public var store: AtelierStore
    public let item: ItemRecord
    public let morphNamespace: Namespace.ID

    @Environment(\.atelierPalette) private var palette
    @ObservedObject private var photogrammetry = PhotogrammetryReconstructionCoordinator.shared
    @Namespace private var chapterPillNamespace
    @Namespace private var craftSubModeNamespace

    // Hero Media & Studio Lighting State
    @State private var lightingEnv: AtelierLightingEnvironment = .daylightGallery6500K
    @State private var heroImage: NSImage? = nil
    @State private var loupeSourceImage: NSImage? = nil
    @State private var isShowing3DTurntable: Bool = false
    @State private var isPhotoImporterPresented: Bool = false

    // Chapter II: Blueprint Pins, 4x Weave Loupe & Vernier Caliper State
    @State private var craftFitSubMode: CraftFitSubMode = .constructionPins
    @State private var isPinPlacementActive: Bool = false
    @State private var selectedPinId: String? = nil
    @State private var garmentPlaneFrame: CGRect = .zero
    @State private var pinCardFrames: [String: CGRect] = [:]

    // Inline Pin Editor Draft State
    @State private var draftPinTitle: String = ""
    @State private var draftPinNote: String = ""
    @State private var draftPinKind: DetailPinKind = .craft
    @State private var draftPinSide: DetailPinMarginSide = .left
    @State private var draftPinCostText: String = ""

    // Mode B: Vernier Fit Dimension Draft State
    @State private var isDimensionsEditorExpanded: Bool = false
    @State private var showAllMeasurementFields: Bool = false
    @State private var dimChestText: String = ""
    @State private var dimShoulderText: String = ""
    @State private var dimSleeveText: String = ""
    @State private var dimLengthText: String = ""
    @State private var dimWaistText: String = ""
    @State private var dimRiseText: String = ""
    @State private var dimThighText: String = ""
    @State private var dimInseamText: String = ""
    @State private var dimHemText: String = ""
    @State private var dimFootLengthText: String = ""
    @State private var dimBallGirthText: String = ""
    @State private var dimInstepGirthText: String = ""
    @State private var dimHeelWidthText: String = ""
    @State private var selectedTargetLastId: String = ""

    // Chapter III: Cryptographic Seal Disclosure & Touch ID Signing State
    @State private var isSigningProvenance: Bool = false
    @State private var provenanceErrorMessage: String? = nil
    @State private var isCryptoSealExpanded: Bool = false

    public init(store: AtelierStore, item: ItemRecord, morphNamespace: Namespace.ID) {
        self.store = store
        self.item = item
        self.morphNamespace = morphNamespace
    }

    private var liveItem: ItemRecord {
        store.displayedItemsSource.first(where: { $0.id == item.id })
            ?? store.items.first(where: { $0.id == item.id })
            ?? item
    }

    private var liveDossier: ItemSpatialDossier {
        store.dossier(for: liveItem)
    }

    private var primarySwatchColor: Color {
        OklchColorEngine.color(from: liveItem.material.oklchPrimary)
    }

    private var resolvedPaletteStops: [OklchColor] {
        liveItem.material.oklchPalette.isEmpty
            ? [liveItem.material.oklchPrimary]
            : liveItem.material.oklchPalette
    }

    public var body: some View {
        let current = liveItem

        ZStack(alignment: .top) {
            chapterBackgroundStage(for: current)

            VStack(spacing: 0) {
                topDossierChrome(for: current)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)

                Group {
                    switch store.activeDossierChapter {
                    case .folio:
                        chapterOneFolioStage(for: current)
                            .transition(.opacity.combined(with: .scale(scale: 0.992)))
                    case .craftAndFit:
                        chapterTwoCraftAndFitStage(for: current)
                            .transition(.opacity.combined(with: .scale(scale: 0.992)))
                    case .houseAndCloth:
                        chapterThreeHouseAndClothStage(for: current)
                            .transition(.opacity.combined(with: .scale(scale: 0.992)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(current.id)-\(current.primaryMediaAsset?.blake3Hash ?? "none")-\(current.primaryMediaAsset?.cutoutHash ?? "raw")") {
            await loadGarmentPlates(for: current)
        }
        .onAppear {
            synchronizeInitialDossierState()
        }
        .onChange(of: current.id) { _, _ in
            isShowing3DTurntable = false
            isPinPlacementActive = false
            provenanceErrorMessage = nil
            synchronizeInitialDossierState()
        }
        .onChange(of: store.activeDossierChapter) { _, newChapter in
            if newChapter != .craftAndFit {
                isPinPlacementActive = false
            } else if selectedPinId == nil {
                selectPin(liveDossier.detailPins.first)
            }
        }
        .fileImporter(
            isPresented: $isPhotoImporterPresented,
            allowedContentTypes: [.image],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                store.attachPhoto(to: current.id, fileURL: url)
            }
        }
    }

    // MARK: - Ambient Z-Axis Chapter Backdrop

    @ViewBuilder
    private func chapterBackgroundStage(for current: ItemRecord) -> some View {
        ZStack {
            if store.activeDossierChapter == .houseAndCloth {
                AmbientGarmentBackdropView(
                    paletteOklch: resolvedPaletteStops,
                    intensity: 0.92
                )

                // Hero garment pushed back in Z-space behind editorial House & Cloth monograph
                GeometryReader { geo in
                    ZStack {
                        if let img = heroImage {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(
                                    maxWidth: min(geo.size.width * 0.56, 620),
                                    maxHeight: min(geo.size.height * 0.74, 620)
                                )
                                .overlay(
                                    lightingEnv.temperatureTint
                                        .blendMode(.softLight)
                                        .allowsHitTesting(false)
                                )
                        } else {
                            engravedTextileFallbackPlate(for: current, compact: false)
                                .frame(width: 420, height: 420)
                        }
                    }
                    .atelierSpatialDepthPushback(depth: 0.72, isDark: palette.isDark)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
                }
                .allowsHitTesting(false)
            } else {
                AmbientGarmentBackdropView(
                    paletteOklch: resolvedPaletteStops,
                    intensity: store.activeDossierChapter == .craftAndFit ? 0.34 : 0.54
                )
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - 1. Top Dossier Chrome

    private func topDossierChrome(for current: ItemRecord) -> some View {
        HStack(alignment: .center, spacing: 12) {
            // Left: Clears native macOS window traffic lights (78pt) -> "← Wardrobe"
            Button {
                store.closeInspectionDrawer()
            } label: {
                HStack(spacing: 6) {
                    Text("←")
                        .font(AtelierTypography.mono(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.accentGold)
                    Text("Wardrobe")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.38)
            }
            .buttonStyle(.plain)
            .help("Return to Wardrobe Gallery (Esc)")
            .padding(.leading, 78)

            Spacer(minLength: 8)

            // Center: Floating Liquid Glass 3-Chapter Pill (I · Folio, II · Craft & Fit, III · House & Cloth)
            AtelierLiquidGlassContainer(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(SpatialDossierChapter.allCases) { chapter in
                        let isActive = store.activeDossierChapter == chapter
                        Button {
                            guard store.activeDossierChapter != chapter else { return }
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                store.activeDossierChapter = chapter
                            }
                            AtelierHaptics.drawerTransition()
                        } label: {
                            Text(chapter.romanTitle)
                                .font(isActive ? AtelierTypography.bodyMedium : AtelierTypography.body)
                                .foregroundStyle(isActive ? palette.inkPrimary : palette.inkSecondary)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 6.5)
                                .background {
                                    if isActive {
                                        Capsule(style: .continuous)
                                            .fill(palette.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.055))
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(palette.accentGold.opacity(0.54), lineWidth: 0.75)
                                            )
                                            .matchedGeometryEffect(id: "activeDossierChapterPill", in: chapterPillNamespace)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.46)
            }

            Spacer(minLength: 8)

            // Right: Studio Lighting Pills/Menu, Discreet Toggle, Favorite, +1 Wear, Edit
            HStack(spacing: 8) {
                studioLightingSelectorPill

                HStack(spacing: 2) {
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
                    .help(store.isDiscreetMode ? "Reveal Acquisition Valuations" : "Discreet Mode — Mask Valuations")

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 13)

                    Button {
                        store.toggleFavorite(for: current.id)
                    } label: {
                        Image(systemName: current.favorite ? "heart.fill" : "heart")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(current.favorite ? palette.accentGold : palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6.5)
                    }
                    .buttonStyle(.plain)
                    .help(current.favorite ? "Remove Favourite Mark" : "Mark as Wardrobe Favourite")
                }
                .padding(.horizontal, 2)
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.28)

                // +1 Wear (with optional weather exposure menu)
                HStack(spacing: 0) {
                    Button {
                        store.logWear(for: current.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(palette.accentGold)
                            Text("1 Wear")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 8)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .help("Record +1 rotation wear & start cedar recovery window")

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 13)

                    Menu {
                        ForEach(WeatherExposure.allOrder, id: \.self) { weather in
                            Button {
                                store.logWear(for: current.id, weather: weather)
                            } label: {
                                Label("Log Wear — \(weather.displayLabel)", systemImage: weather.sfSymbol)
                            }
                        }
                        if current.wearCount > 0 {
                            Divider()
                            Button {
                                store.decrementWear(for: current.id)
                            } label: {
                                Label("Adjust −1 Wear", systemImage: "minus")
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.inkSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 7)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                .atelierFloatingGlassCapsule(goldRimOpacity: 0.56)

                // Edit
                Button {
                    store.activeEditorMode = .edit(current)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "pencil")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSecondary)
                        Text("Edit")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .atelierFloatingGlassCapsule(goldRimOpacity: 0.34)
                }
                .buttonStyle(.plain)
                .help("Edit Piece Specifications")
            }
            .padding(.trailing, 22)
        }
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    private var studioLightingSelectorPill: some View {
        Menu {
            ForEach(AtelierLightingEnvironment.allCases) { env in
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        lightingEnv = env
                    }
                } label: {
                    HStack {
                        Text(env.rawValue)
                        if lightingEnv == env {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(lightingDotColor(for: lightingEnv))
                    .frame(width: 6.5, height: 6.5)
                Text(lightingEnv.rawValue)
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(palette.inkTertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .atelierFloatingGlassCapsule(goldRimOpacity: 0.34)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Studio Garment Lighting Kelvin Environment")
    }

    private func lightingDotColor(for env: AtelierLightingEnvironment) -> Color {
        switch env {
        case .daylightGallery6500K:
            return OklchColorEngine.displayP3Color(l: 0.88, c: 0.035, hDegrees: 235)
        case .boutiqueTungsten3200K:
            return OklchColorEngine.displayP3Color(l: 0.80, c: 0.125, hDegrees: 78)
        case .eveningLounge2700K:
            return OklchColorEngine.displayP3Color(l: 0.72, c: 0.145, hDegrees: 58)
        }
    }

    private var mappedTurntablePreset: TurntableLightingPreset {
        switch lightingEnv {
        case .daylightGallery6500K: return .daylight
        case .boutiqueTungsten3200K: return .goldenHour
        case .eveningLounge2700K: return .eveningTungsten
        }
    }

    // =========================================================================
    // MARK: - 2. Chapter I — I · Folio (Architectural Two-Column Gallery)
    // =========================================================================

    private func chapterOneFolioStage(for current: ItemRecord) -> some View {
        GeometryReader { geo in
            let leftWidth = max(380, min(geo.size.width * 0.49, 680))

            HStack(alignment: .top, spacing: 0) {
                // Left Hero Stage Plinth
                folioHeroStageColumn(for: current)
                    .frame(width: leftWidth)
                    .frame(maxHeight: .infinity)

                // Architectural 1pt Hairline Divider
                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)

                // Right Sartorial Folio Ledger
                folioSartorialSpecificationColumn(for: current)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func folioHeroStageColumn(for current: ItemRecord) -> some View {
        let resolvedModelURL = current.turntable3DAsset.flatMap { store.resolveTurntable3DModelURL(for: $0) }

        return VStack(spacing: 14) {
            ZStack {
                // 4pt Honed Marble Architectural Plinth
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(palette.surfaceElevated.opacity(palette.isDark ? 0.82 : 0.90))
                    .atelierHonedMarblePlinth(isDark: palette.isDark, veinSubtlety: 0.76)

                if isShowing3DTurntable, let modelURL = resolvedModelURL {
                    HeritageTurntable3DView(
                        modelURL: modelURL,
                        garmentTitle: current.name,
                        initialPreset: mappedTurntablePreset
                    )
                    .padding(12)
                } else {
                    ZStack {
                        // Studio Kelvin Ambient Wash across Plinth
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(lightingEnv.temperatureTint)
                            .allowsHitTesting(false)

                        if let img = heroImage {
                            VStack(spacing: 0) {
                                Spacer(minLength: 16)

                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(.horizontal, 28)
                                    .padding(.top, 20)
                                    // Ambient directional studio shadow + tight contact shadow
                                    .shadow(
                                        color: Color.black.opacity(palette.isDark ? 0.46 : 0.14),
                                        radius: 24,
                                        x: -lightingEnv.lightVectorOffset.width * 0.18,
                                        y: 16
                                    )
                                    .shadow(
                                        color: Color.black.opacity(palette.isDark ? 0.55 : 0.20),
                                        radius: 5,
                                        x: 0,
                                        y: 4
                                    )
                                    .overlay(
                                        lightingEnv.temperatureTint
                                            .blendMode(.softLight)
                                            .allowsHitTesting(false)
                                    )

                                // Grounding plinth contact shadow ellipse
                                Ellipse()
                                    .fill(
                                        RadialGradient(
                                            colors: [
                                                Color.black.opacity(palette.isDark ? 0.38 : 0.13),
                                                Color.clear
                                            ],
                                            center: .center,
                                            startRadius: 4,
                                            endRadius: 130
                                        )
                                    )
                                    .frame(width: 240, height: 18)
                                    .padding(.bottom, 18)

                                Spacer(minLength: 12)
                            }
                        } else {
                            engravedTextileFallbackPlate(for: current, compact: false)
                                .padding(28)
                        }
                    }
                    .matchedGeometryEffect(
                        id: "garment-hero-\(current.id)",
                        in: morphNamespace,
                        isSource: store.inspectedItemId == current.id && store.activeDossierChapter == .folio
                    )
                }

                // Engraved 1pt Brushed Champagne Gold Registration Corners
                AtelierGoldRegistrationCorners(length: 11, lineWidth: 1.0, inset: 8, opacity: 0.85)

                // Top-left Folio Plate Index & Kelvin Stamp
                VStack {
                    HStack {
                        Text("PLATE I · \(lightingEnv.rawValue.uppercased())")
                            .font(AtelierTypography.folioIndex)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkTertiary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(palette.canvas.opacity(0.76))
                            )

                        Spacer()

                        if resolvedModelURL != nil {
                            Button {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                                    isShowing3DTurntable.toggle()
                                }
                                AtelierHaptics.drawerTransition()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: isShowing3DTurntable ? "photo" : "cube.transparent")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(palette.accentGold)
                                    Text(isShowing3DTurntable ? "2D Cutout Plate" : "3D Turntable (.usdz)")
                                        .font(AtelierTypography.microBadge)
                                        .foregroundStyle(palette.inkPrimary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(palette.surfaceElevated.opacity(0.92))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 1)
            )

            // Bottom Architectural Media & Turntable Bar
            HStack(spacing: 8) {
                Button {
                    isPhotoImporterPresented = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accentGold)
                        Text(heroImage == nil ? "Attach Photograph…" : "Replace Photograph…")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    pickDirect3DModelFile(for: current)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cube")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accentGold)
                        Text(resolvedModelURL == nil ? "Attach .usdz 3D…" : "Update .usdz…")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(photogrammetry.isReconstructing)

                Spacer()

                Button {
                    TearOffPanelController.shared.toggleOpticalLoupe(store: store, for: current)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.accentGold)
                        Text("Loupe")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Open Floating Optical Weave Loupe (Spacebar)")
            }
        }
        .padding(24)
    }

    /// Fallback engraved gold & Metal micro-surface textile plate when no garment photograph is attached yet.
    private func engravedTextileFallbackPlate(for current: ItemRecord, compact: Bool) -> some View {
        let stops = resolvedPaletteStops

        return VStack(spacing: compact ? 14 : 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(primarySwatchColor)
                    .frame(width: compact ? 140 : 210, height: compact ? 168 : 246)
                    .atelierMaterialSwatch(
                        fabricType: current.material.fabricType,
                        sheen: current.material.sheen,
                        roughness: current.material.roughness,
                        lightOffset: lightingEnv.lightVectorOffset
                    )
                    .overlay(
                        lightingEnv.temperatureTint
                            .blendMode(.softLight)
                            .allowsHitTesting(false)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(palette.accentGold.opacity(0.68), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.14), radius: 18, x: 0, y: 10)

                AtelierGoldRegistrationCorners(length: 8, lineWidth: 1.0, inset: 7, opacity: 0.9)
                    .frame(width: compact ? 140 : 210, height: compact ? 168 : 246)

                VStack(spacing: 8) {
                    Image(systemName: current.category.sfSymbol)
                        .font(.system(size: compact ? 26 : 34, weight: .light))
                        .foregroundStyle(current.material.oklchPrimary.l > 0.70 ? Color.black.opacity(0.78) : Color.white.opacity(0.90))

                    Text(current.material.fabricType.displayLabel.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.4)
                        .foregroundStyle(current.material.oklchPrimary.l > 0.70 ? Color.black.opacity(0.68) : Color.white.opacity(0.84))
                }
            }

            if !compact {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(OklchColorEngine.color(from: stop))
                                .frame(width: 22, height: 10)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                                )
                        }
                    }

                    Text("\(current.material.colorName.isEmpty ? current.category.displayLabel : current.material.colorName) · Tactile Textile Plate")
                        .font(AtelierTypography.serifItalic(size: 14))
                        .foregroundStyle(palette.inkSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Right Sartorial Folio Column (Zero Nested Bento Boxes)

    private func folioSartorialSpecificationColumn(for current: ItemRecord) -> some View {
        let maker = store.maker(for: current)
        let mill = store.mill(for: current)
        let houseName = maker?.name ?? (current.brand.isEmpty ? "Private Commission" : current.brand)
        let workshopLoc: String = {
            if let mk = maker {
                return "\(mk.workshopCity), \(mk.country)"
            }
            return current.category.displayLabel
        }()

        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Masthead: House & Workshop Eyebrow + 30pt Display Serif Title + Status Badge
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("\(houseName.uppercased()) · \(workshopLoc.uppercased())")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.6)
                            .foregroundStyle(palette.accentGold)

                        Spacer()

                        GarmentStatusBadge(status: current.status)
                    }

                    Text(current.name)
                        .font(AtelierTypography.folioDisplayTitle)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !current.notes.isEmpty {
                        Text(current.notes)
                            .font(AtelierTypography.serifItalic(size: 15))
                            .foregroundStyle(palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }

                hairlineDivider

                // Architectural Tabular Specifications
                sartorialSpecificationsTable(for: current, mill: mill)

                hairlineDivider

                // Tactile Care & Cedar Recovery Checklist
                folioCareAndCedarSection(for: current)

                // Watchlist "Before You Acquire" Forecast (Strictly Sartorial Copy)
                if current.status == .watchlist {
                    hairlineDivider
                    watchlistAcquisitionForecastSection(for: current)
                }

                hairlineDivider

                // Discreet-Mode-Aware Acquisition Summary & Courier Tracking
                folioAcquisitionSummarySection(for: current)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 30)
        }
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(palette.borderHairline)
            .frame(height: 1)
    }

    private func sartorialSpecificationsTable(for current: ItemRecord, mill: MaterialMillRecord?) -> some View {
        let nowMs = AtelierStore.currentTimestampMs()
        let isCedarResting = (current.care.cedarRestUntilMs ?? 0) > nowMs
        let clothDetail: String = {
            var parts: [String] = []
            if !current.material.colorName.isEmpty {
                parts.append(current.material.colorName)
            }
            parts.append(current.material.fabricType.displayLabel)
            if let fiber = current.material.fiberComposition, !fiber.isEmpty {
                parts.append(fiber)
            } else if let millName = mill?.name {
                parts.append(millName)
            }
            return parts.joined(separator: " · ")
        }()
        let rotationDetail: String = {
            let base = "\(current.wearCount) recorded wear\(current.wearCount == 1 ? "" : "s")"
            if let last = current.lastWornLabel, !last.isEmpty {
                return "\(base) · Last worn \(last)"
            }
            return base
        }()

        return VStack(alignment: .leading, spacing: 0) {
            Text("SARTORIAL SPECIFICATIONS")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.5)
                .foregroundStyle(palette.inkTertiary)
                .padding(.bottom, 12)

            specificationRow(
                label: "Stamped Size",
                value: current.sizeLabel.isEmpty ? "Unmarked / Bespoke" : current.sizeLabel,
                isMono: true
            )
            specificationRow(
                label: "Cloth / Leather",
                value: clothDetail,
                swatchColor: primarySwatchColor
            )
            specificationRow(
                label: "Season",
                value: current.season.displayLabel
            )
            specificationRow(
                label: "Recorded Rotation",
                value: rotationDetail,
                isMono: true
            )

            HStack(alignment: .center, spacing: 12) {
                Text("Cedar Recovery")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 138, alignment: .leading)

                if isCedarResting {
                    CedarRestHaloBadge(cedarRestUntilMs: current.care.cedarRestUntilMs, compact: true)
                } else {
                    Text("Rested & ready for rotation")
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()
            }
            .padding(.vertical, 9)
        }
    }

    private func specificationRow(
        label: String,
        value: String,
        isMono: Bool = false,
        swatchColor: Color? = nil
    ) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 138, alignment: .leading)

                HStack(spacing: 8) {
                    if let swatch = swatchColor {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(swatch)
                            .frame(width: 11, height: 11)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .strokeBorder(palette.borderStrong, lineWidth: 0.75)
                            )
                    }

                    Text(value)
                        .font(isMono ? AtelierTypography.ledgerNumber : AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }
            .padding(.vertical, 9)

            Rectangle()
                .fill(palette.borderHairline.opacity(0.65))
                .frame(height: 0.75)
        }
    }

    // MARK: - Tactile Care & Cedar Recovery

    private func folioCareAndCedarSection(for current: ItemRecord) -> some View {
        let tasks = CareChecklistCatalog.tasks(for: current.category)
        let completedIds = Set(current.care.completedTaskIds)
        let completedCount = tasks.filter { completedIds.contains($0.id) }.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text("TACTILE CARE & CEDAR RECOVERY")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.5)
                    .foregroundStyle(palette.inkTertiary)

                Spacer()

                CedarRestHaloBadge(cedarRestUntilMs: current.care.cedarRestUntilMs, compact: true)

                Text("\(completedCount)/\(tasks.count) COMPLETE")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(completedCount == tasks.count && !tasks.isEmpty ? palette.statusVerdigris : palette.inkSecondary)
            }

            if current.care.needsConditioningAlert {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(palette.accentGold)
                        .frame(width: 2, height: 16)
                    Text(current.care.conditioningAlertMessage ?? "Grain nourishment due following recent rotation or wet-weather wear.")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentGold)
                }
                .padding(.vertical, 4)
            }

            VStack(spacing: 0) {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { idx, task in
                    let isDone = completedIds.contains(task.id)
                    Button {
                        store.toggleCareTask(for: current.id, task: task)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(isDone ? palette.accentGold : Color.clear)
                                    .frame(width: 15, height: 15)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                            .strokeBorder(isDone ? palette.accentGold : palette.borderStrong, lineWidth: 1)
                                    )

                                if isDone {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(palette.canvas)
                                }
                            }

                            Text(task.label)
                                .font(AtelierTypography.body)
                                .foregroundStyle(isDone ? palette.inkSecondary : palette.inkPrimary)
                                .strikethrough(isDone, color: palette.inkTertiary)

                            Spacer()

                            if task.isConditioning {
                                Text("CONDITIONING")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(1.0)
                                    .foregroundStyle(palette.accentGold)
                            }
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < tasks.count - 1 {
                        Rectangle()
                            .fill(palette.borderHairline.opacity(0.55))
                            .frame(height: 0.75)
                    }
                }
            }
        }
    }

    // MARK: - Watchlist "Before You Acquire" Forecast (100% Sartorial Copy + 24m Gold CPW Curve)

    @ViewBuilder
    private func watchlistAcquisitionForecastSection(for current: ItemRecord) -> some View {
        let report = store.simulateWatchlistCandidate(itemId: current.id)
        let cur = current.financials.currency

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("BEFORE YOU ACQUIRE · ROTATION FORECAST")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.5)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                Text("24-MONTH PROJECTION")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
            }

            if let report {
                let overlapPct = Double(report.visualRedundancyPct)
                let cpw12Minor = report.cpwCurve24m.first(where: { $0.monthOffset == 12 })?.projectedCpwMinor
                let cpw24Minor = report.cpwCurve24m.last?.projectedCpwMinor
                let closestTitles: [String] = report.closestExistingItemIds.compactMap { existingId in
                    store.items.first(where: { $0.id == existingId })?.name
                }

                // Editorial Sartorial Counsel (Discreet-Mode-Aware, Zero ML Jargon)
                Text(sartorialWatchlistCounsel(
                    report: report,
                    closestTitles: closestTitles,
                    formatted24mCpw: store.formatMoney(cpw24Minor, currency: cur)
                ))
                .font(AtelierTypography.serifItalic(size: 14.5))
                .foregroundStyle(palette.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

                // Architectural Three-Column Telemetry Strip separated by 1pt Vertical Hairlines
                HStack(spacing: 0) {
                    forecastMetricBlock(
                        eyebrow: "WARDROBE OVERLAP",
                        metric: String(format: "%.0f%%", overlapPct),
                        detail: overlapPct >= 68 ? "Closely echoes existing cloth" : (overlapPct <= 35 ? "Distinct silhouette gap" : "Complementary tonal range"),
                        tint: overlapPct >= 70 ? palette.dangerCrimson : palette.inkPrimary
                    )

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 52)
                        .padding(.horizontal, 16)

                    forecastMetricBlock(
                        eyebrow: "UNLOCKED ENSEMBLES",
                        metric: "\(report.unlockedOutfitCount)",
                        detail: String(format: "~%.1f wears / month cadence", report.projectedMonthlyWears),
                        tint: palette.accentGold
                    )

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 52)
                        .padding(.horizontal, 16)

                    forecastMetricBlock(
                        eyebrow: "24-MO COST / WEAR",
                        metric: store.formatMoney(cpw24Minor, currency: cur),
                        detail: "12-mo: \(store.formatMoney(cpw12Minor, currency: cur))",
                        tint: palette.inkPrimary
                    )
                }

                // Brushed-Gold Vector 24-Month Cost-Per-Wear Amortization Curve
                if !report.cpwCurve24m.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        watchlistGoldCpwCurveCanvas(points: report.cpwCurve24m, currency: cur)
                            .frame(height: 126)

                        HStack {
                            Text("Month 1 (\(store.formatMoney(report.cpwCurve24m.first?.projectedCpwMinor, currency: cur)))")
                            Spacer()
                            Text("Month 12 (\(store.formatMoney(cpw12Minor, currency: cur)))")
                            Spacer()
                            Text("Month 24 (\(store.formatMoney(cpw24Minor, currency: cur)))")
                        }
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                    }
                    .padding(.top, 4)
                }

                if !closestTitles.isEmpty {
                    Text("Closest existing companions: \(closestTitles.joined(separator: " · "))")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }
            } else {
                Text("Record an estimated acquisition price to project 24-month cost-per-wear and wardrobe pairing breadth.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }
        }
    }

    private func sartorialWatchlistCounsel(
        report: WatchlistSimulationReport,
        closestTitles: [String],
        formatted24mCpw: String
    ) -> String {
        let pct = Int(report.visualRedundancyPct.rounded())
        let companion = closestTitles.first ?? "an existing wardrobe staple"
        if report.visualRedundancyPct >= 70.0 {
            return "Shares \(pct)% tonal and silhouette overlap with \(companion). Opens \(report.unlockedOutfitCount) tailored pairings and amortizes to \(formatted24mCpw) per wear at twenty-four months—best commissioned only if retiring a similar piece."
        } else if report.visualRedundancyPct <= 35.0 && report.unlockedOutfitCount >= 3 {
            return "Fills a genuine seasonal gap (\(pct)% archive overlap), unlocking \(report.unlockedOutfitCount) new ensemble pairings at roughly \(String(format: "%.1f", report.projectedMonthlyWears)) wears each month toward \(formatted24mCpw) per wear by year two."
        } else {
            return "A measured wardrobe addition (\(pct)% archive overlap) that anchors \(report.unlockedOutfitCount) cross-wardrobe ensembles and settles to \(formatted24mCpw) per wear across twenty-four months of steady rotation."
        }
    }

    private func forecastMetricBlock(eyebrow: String, metric: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.1)
                .foregroundStyle(palette.inkTertiary)
            Text(metric)
                .font(AtelierTypography.kpiMetric)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func watchlistGoldCpwCurveCanvas(points: [CpwProjectionPoint], currency: CurrencyCode) -> some View {
        Canvas { ctx, size in
            guard points.count >= 2, size.width > 24, size.height > 24 else { return }

            let inset = EdgeInsets(top: 12, leading: 6, bottom: 14, trailing: 6)
            let plotRect = CGRect(
                x: inset.leading,
                y: inset.top,
                width: size.width - inset.leading - inset.trailing,
                height: size.height - inset.top - inset.bottom
            )

            // Architectural horizontal reference hairlines
            for frac in [0.0, 0.5, 1.0] {
                let y = plotRect.minY + CGFloat(frac) * plotRect.height
                var grid = Path()
                grid.move(to: CGPoint(x: plotRect.minX, y: y))
                grid.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                ctx.stroke(
                    grid,
                    with: .color(palette.borderHairline.opacity(0.65)),
                    style: StrokeStyle(lineWidth: 0.75, dash: frac == 0.5 ? [3, 3] : [])
                )
            }

            let values = points.map { Double($0.projectedCpwMinor) }
            let minVal = values.min() ?? 0
            let maxVal = max(values.max() ?? 1, minVal + 1)

            func pointPosition(index: Int, cpw: Double) -> CGPoint {
                let tX = CGFloat(index) / CGFloat(max(points.count - 1, 1))
                let normY = (cpw - minVal) / (maxVal - minVal)
                let x = plotRect.minX + tX * plotRect.width
                let y = plotRect.maxY - CGFloat(normY) * plotRect.height
                return CGPoint(x: x, y: y)
            }

            let coords: [CGPoint] = points.enumerated().map { idx, pt in
                pointPosition(index: idx, cpw: Double(pt.projectedCpwMinor))
            }

            // Area fill beneath amortization curve
            var fillPath = Path()
            if let first = coords.first, let last = coords.last {
                fillPath.move(to: CGPoint(x: first.x, y: plotRect.maxY))
                for pt in coords {
                    fillPath.addLine(to: pt)
                }
                fillPath.addLine(to: CGPoint(x: last.x, y: plotRect.maxY))
                fillPath.closeSubpath()
                ctx.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            palette.accentGold.opacity(palette.isDark ? 0.26 : 0.18),
                            palette.accentGold.opacity(0.01)
                        ]),
                        startPoint: CGPoint(x: plotRect.midX, y: plotRect.minY),
                        endPoint: CGPoint(x: plotRect.midX, y: plotRect.maxY)
                    )
                )
            }

            // Brushed Champagne-Gold Vector Curve
            var curvePath = Path()
            for (idx, pt) in coords.enumerated() {
                if idx == 0 {
                    curvePath.move(to: pt)
                } else {
                    curvePath.addLine(to: pt)
                }
            }
            ctx.stroke(
                curvePath,
                with: .color(palette.accentGold),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )

            // Milestone Diamond Anchors (Month 1, 6, 12, 24)
            for (idx, sample) in points.enumerated() where [1, 6, 12, 24].contains(sample.monthOffset) {
                let pt = coords[idx]
                let d: CGFloat = sample.monthOffset == 24 ? 4.5 : 3.4
                var diamond = Path()
                diamond.move(to: CGPoint(x: pt.x, y: pt.y - d))
                diamond.addLine(to: CGPoint(x: pt.x + d, y: pt.y))
                diamond.addLine(to: CGPoint(x: pt.x, y: pt.y + d))
                diamond.addLine(to: CGPoint(x: pt.x - d, y: pt.y))
                diamond.closeSubpath()
                ctx.fill(diamond, with: .color(palette.accentGold))
            }
        }
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(palette.surfaceElevated.opacity(palette.isDark ? 0.55 : 0.70))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(palette.goldHairline, lineWidth: 0.75)
        )
    }

    // MARK: - Discreet-Mode-Aware Acquisition Summary & Courier Tracking

    private func folioAcquisitionSummarySection(for current: ItemRecord) -> some View {
        let cur = current.financials.currency
        let landedMinor = current.effectiveLandedMinor ?? current.financials.priceMinor
        let cpwValue: String = {
            if let cpw = current.costPerWearMinor {
                return store.formatMoney(cpw, currency: cur)
            }
            return store.isDiscreetMode ? "••••" : "Log 1st wear"
        }()
        let shippingAndDutyText: String = {
            let ship = current.financials.shippingMinor ?? 0
            let duty = current.financials.dutyUsdMinor ?? 0
            if ship == 0 && duty == 0 {
                return store.isDiscreetMode ? "••••" : "Complimentary / Domestic"
            }
            if store.isDiscreetMode {
                return "••••"
            }
            var segments: [String] = []
            if ship > 0 {
                segments.append("\(cur.formatMinor(ship)) courier")
            }
            if duty > 0 {
                segments.append("\(CurrencyCode.usd.formatMinor(duty)) duty")
            }
            return segments.joined(separator: " + ")
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("ACQUISITION & VALUATION LEDGER")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.5)
                    .foregroundStyle(palette.inkTertiary)

                Spacer()

                if store.isDiscreetMode {
                    Text("DISCREET MODE")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.accentGold)
                }
            }

            VStack(spacing: 8) {
                ledgerLine(label: "Paid", value: store.formatMoney(current.financials.priceMinor, currency: cur))

                if let retail = current.financials.retailPriceMinor {
                    ledgerLine(label: "Retail Reference", value: store.formatMoney(retail, currency: cur))
                }

                if let savings = current.retailSavingsMinor {
                    ledgerLine(
                        label: "Archive Privilege / Savings",
                        value: store.isDiscreetMode ? "••••" : "−\(store.formatMoney(savings, currency: cur))",
                        valueTint: palette.statusVerdigris
                    )
                }

                ledgerLine(label: "Shipping / Duty", value: shippingAndDutyText)

                Rectangle()
                    .fill(palette.borderHairline)
                    .frame(height: 1)
                    .padding(.vertical, 2)

                ledgerLine(
                    label: "Landed Total",
                    value: store.formatMoney(landedMinor, currency: cur),
                    emphasize: true
                )

                ledgerLine(
                    label: "Cost-Per-Wear",
                    value: cpwValue,
                    valueTint: palette.accentGold,
                    emphasize: true
                )
            }

            // Courier Waybill & Commission Dispatch Strip when .inTransit or .commissioned (or tracking present)
            if current.status == .inTransit
                || current.status == .commissioned
                || !current.shipment.tracking.isEmpty
                || !current.shipment.orderRef.isEmpty {
                courierDispatchStrip(for: current)
                    .padding(.top, 6)
            }
        }
    }

    private func ledgerLine(
        label: String,
        value: String,
        valueTint: Color? = nil,
        emphasize: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(emphasize ? AtelierTypography.bodyMedium : AtelierTypography.caption)
                .foregroundStyle(emphasize ? palette.inkPrimary : palette.inkSecondary)

            Spacer()

            Text(value)
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(valueTint ?? palette.inkPrimary)
        }
    }

    private func courierDispatchStrip(for current: ItemRecord) -> some View {
        let dossier = liveDossier
        let headline: String = {
            if !current.shipment.orderRef.isEmpty {
                return current.shipment.orderRef
            }
            if let stage = dossier.commissionStage, !stage.isEmpty {
                return stage
            }
            return current.status == .commissioned ? "Benchmade Commission Active" : "Inbound Courier Waybill"
        }()

        return HStack(spacing: 12) {
            Rectangle()
                .fill(palette.accentGold)
                .frame(width: 2, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(AtelierTypography.bodyMedium)
                    .foregroundStyle(palette.inkPrimary)

                if !current.shipment.tracking.isEmpty {
                    Text("\(current.shipment.carrier.isEmpty ? "Courier" : current.shipment.carrier) · \(current.shipment.tracking)")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                } else if let target = dossier.targetDispatchLabel, !target.isEmpty {
                    Text(target)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.accentGold)
                }
            }

            Spacer()

            if !current.shipment.tracking.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(current.shipment.tracking, forType: .string)
                    store.presentToast("Copied waybill tracking code")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkSecondary)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Copy Courier Tracking Number")
            }

            if let trackingURL = current.resolvedTrackingURL {
                Button {
                    NSWorkspace.shared.open(trackingURL)
                } label: {
                    HStack(spacing: 4) {
                        Text("Track Courier")
                            .font(AtelierTypography.microBadge)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.accentGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceInset.opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    // =========================================================================
    // MARK: - 3. Chapter II — II · Craft & Fit (Blueprint Pins & Vernier Fit)
    // =========================================================================

    private func chapterTwoCraftAndFitStage(for current: ItemRecord) -> some View {
        VStack(spacing: 0) {
            craftAndFitSubModeToolbar(for: current)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            switch craftFitSubMode {
            case .constructionPins:
                blueprintPinsStage(for: current)
            case .vernierFit:
                vernierFitToleranceStage(for: current)
            }
        }
    }

    private func craftAndFitSubModeToolbar(for current: ItemRecord) -> some View {
        HStack(spacing: 12) {
            // Sub-mode switcher: Construction & Work-Order Pins vs Vernier Fit Tolerance
            HStack(spacing: 3) {
                ForEach(CraftFitSubMode.allCases) { mode in
                    let isSelected = craftFitSubMode == mode
                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            craftFitSubMode = mode
                            if mode != .constructionPins {
                                isPinPlacementActive = false
                            }
                        }
                        AtelierHaptics.drawerTransition()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isSelected ? palette.accentGold : palette.inkTertiary)
                            Text(mode.rawValue)
                                .font(isSelected ? AtelierTypography.captionMedium : AtelierTypography.caption)
                                .foregroundStyle(isSelected ? palette.inkPrimary : palette.inkSecondary)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(palette.surfaceElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "craftSubModeSelection", in: craftSubModeNamespace)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 0.75))

            if craftFitSubMode == .constructionPins {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isPinPlacementActive.toggle()
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isPinPlacementActive ? "scope" : "plus.diamond")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(isPinPlacementActive ? "Click Garment Plane to Anchor Pin…" : "+ Pin Detail")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(isPinPlacementActive ? palette.canvas : palette.accentGold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isPinPlacementActive ? palette.accentGold : palette.surfaceElevated)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(palette.accentGold.opacity(0.65), lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            // Action Bar: Pop Out Optical Loupe (Space) & Export Tailor & Cobbler Work-Order (PDF)
            Button {
                TearOffPanelController.shared.toggleOpticalLoupe(store: store)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accentGold)
                    Text("Pop Out Optical Loupe (Space)")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                store.exportTailorWorkOrderPDF(for: current)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accentGold)
                    Text("Export Tailor & Cobbler Work-Order (PDF)")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.85))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 11)
        .background(palette.canvas.opacity(0.75))
    }

    // MARK: - Mode A: 3-Column Blueprint Margin Pins + Gold Leader Canvas + 4× Optical Weave Loupe

    private func blueprintPinsStage(for current: ItemRecord) -> some View {
        let dossier = liveDossier
        let allPins = dossier.detailPins
        let leftPins = allPins
            .filter { $0.marginSide == .left }
            .sorted { $0.v < $1.v }
        let rightPins = allPins
            .filter { $0.marginSide == .right }
            .sorted { $0.v < $1.v }
        let activePin: SpatialDetailPin? = {
            if let selId = selectedPinId, let match = allPins.first(where: { $0.id == selId }) {
                return match
            }
            return allPins.first
        }()

        return VStack(spacing: 0) {
            // Three-Column Architectural Blueprint Stage Overlaid with Full-Width Gold Leader Canvas
            ZStack {
                HStack(alignment: .center, spacing: 26) {
                    // Left Margin Callouts (250pt — Never Covers Garment)
                    blueprintMarginColumn(
                        side: .left,
                        pins: leftPins,
                        allPins: allPins,
                        activePinId: activePin?.id,
                        currency: current.financials.currency
                    )
                    .frame(width: 250)

                    // Central Garment Blueprint Plane
                    centralBlueprintGarmentPlane(
                        for: current,
                        pins: allPins,
                        activePinId: activePin?.id
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Right Margin Callouts (250pt — Never Covers Garment)
                    blueprintMarginColumn(
                        side: .right,
                        pins: rightPins,
                        allPins: allPins,
                        activePinId: activePin?.id,
                        currency: current.financials.currency
                    )
                    .frame(width: 250)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)

                // Full-Width Brushed Champagne-Gold Leader Line & Diamond Anchor Canvas
                blueprintGoldLeadersCanvas(pins: allPins, activePinId: activePin?.id)
                    .allowsHitTesting(false)
            }
            .coordinateSpace(name: "blueprintStage")
            .onPreferenceChange(BlueprintPlaneFrameKey.self) { rect in
                if rect != garmentPlaneFrame {
                    garmentPlaneFrame = rect
                }
            }
            .onPreferenceChange(BlueprintPinCardFramesKey.self) { map in
                if map != pinCardFrames {
                    pinCardFrames = map
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 1)

            // Bottom Inline 4× Optical Weave Loupe & Pin Specification Editor Plinth
            if let pin = activePin {
                inlineOpticalLoupeAndPinEditorStrip(for: current, dossier: dossier, pin: pin)
            } else {
                emptyBlueprintPinFooter(for: current)
            }
        }
    }

    private func blueprintMarginColumn(
        side: DetailPinMarginSide,
        pins: [SpatialDetailPin],
        allPins: [SpatialDetailPin],
        activePinId: String?,
        currency: CurrencyCode
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(side == .left ? "LEFT MARGIN CALLOUTS" : "RIGHT MARGIN CALLOUTS")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.4)
                .foregroundStyle(palette.inkTertiary)
                .frame(maxWidth: .infinity, alignment: side == .left ? .leading : .trailing)

            if pins.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No \(side == .left ? "port" : "starboard") callouts")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)
                    Text("Click \"+ Pin Detail\" and tap the \(side == .left ? "left" : "right") half of the garment plane.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkTertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(palette.borderHairline, style: StrokeStyle(lineWidth: 0.75, dash: [4, 3]))
                )
            } else {
                ForEach(pins, id: \.id) { pin in
                    let ordinal = (allPins.firstIndex(where: { $0.id == pin.id }) ?? 0) + 1
                    let isSelected = pin.id == activePinId
                    blueprintMarginCalloutCard(
                        pin: pin,
                        ordinal: ordinal,
                        isSelected: isSelected,
                        currency: currency
                    )
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: BlueprintPinCardFramesKey.self,
                                value: [pin.id: proxy.frame(in: .named("blueprintStage"))]
                            )
                        }
                    )
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func blueprintMarginCalloutCard(
        pin: SpatialDetailPin,
        ordinal: Int,
        isSelected: Bool,
        currency: CurrencyCode
    ) -> some View {
        let kindTint = pin.kind == .alteration ? palette.statusVerdigris : palette.accentGold

        return Button {
            selectPin(pin)
            AtelierHaptics.drawerTransition()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(String(format: "◆ %02d", ordinal))
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.accentGold)

                    Text(pin.kind == .craft ? "CRAFT" : "WORK-ORDER")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.1)
                        .foregroundStyle(kindTint)

                    Spacer()

                    if let costMinor = pin.alterationCostMinor, costMinor > 0 {
                        Text(store.formatMoney(costMinor, currency: currency))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(kindTint)
                    } else {
                        Text(String(format: "%.2f, %.2f", pin.u, pin.v))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                    }
                }

                Text(pin.title.isEmpty ? "Untitled Specification" : pin.title)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                if !pin.note.isEmpty {
                    Text(pin.note)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 250, alignment: .leading)
            .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: isSelected)
            .overlay {
                if isSelected {
                    AtelierGoldRegistrationCorners(length: 7, lineWidth: 1.0, inset: 3.5, opacity: 0.85)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func centralBlueprintGarmentPlane(
        for current: ItemRecord,
        pins: [SpatialDetailPin],
        activePinId: String?
    ) -> some View {
        GeometryReader { geo in
            let planeSize = geo.size
            let subjectRect = fittedSubjectRect(in: planeSize, image: heroImage)

            ZStack(alignment: .topLeading) {
                // Architectural Drafting Grid Plinth
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(palette.surfaceElevated.opacity(palette.isDark ? 0.80 : 0.90))
                    .atelierHonedMarblePlinth(isDark: palette.isDark, veinSubtlety: 0.65)

                blueprintReticleGridCanvas
                    .allowsHitTesting(false)

                // Garment Subject Image or Textile Plate inside Exact Subject Rect
                Group {
                    if let img = heroImage {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .shadow(
                                color: Color.black.opacity(palette.isDark ? 0.44 : 0.14),
                                radius: 18,
                                x: 0,
                                y: 10
                            )
                            .overlay(
                                lightingEnv.temperatureTint
                                    .blendMode(.softLight)
                                    .allowsHitTesting(false)
                            )
                    } else {
                        engravedTextileFallbackPlate(for: current, compact: true)
                    }
                }
                .frame(width: subjectRect.width, height: subjectRect.height)
                .position(x: subjectRect.midX, y: subjectRect.midY)
                .allowsHitTesting(false)

                // Interactive Hit-Targets on Each Pin's Diamond Anchor
                if !isPinPlacementActive {
                    ForEach(pins, id: \.id) { pin in
                        let px = subjectRect.minX + CGFloat(pin.u) * subjectRect.width
                        let py = subjectRect.minY + CGFloat(pin.v) * subjectRect.height
                        Button {
                            selectPin(pin)
                            AtelierHaptics.drawerTransition()
                        } label: {
                            Circle()
                                .fill(Color.clear)
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .position(x: px, y: py)
                        .help(pin.title)
                    }
                }

                AtelierGoldRegistrationCorners(
                    length: 10,
                    lineWidth: 1.0,
                    inset: 7,
                    opacity: isPinPlacementActive ? 1.0 : 0.72
                )

                // Top-Center Blueprint Scale & Active Placement Banner
                HStack {
                    Text("ORTHOGRAPHIC GARMENT PLANE · UV [0.00–1.00]")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                    Spacer()
                    if isPinPlacementActive {
                        Text("TAP GARMENT TO ANCHOR CALLOUT ◆")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.2)
                            .foregroundStyle(palette.accentGold)
                    } else {
                        Text("\(pins.count) PIN\(pins.count == 1 ? "" : "S")")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.accentGold)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(
                        isPinPlacementActive ? palette.accentGold : palette.borderHairline,
                        lineWidth: isPinPlacementActive ? 1.2 : 1.0
                    )
            )
            .contentShape(Rectangle())
            .simultaneousGesture(
                SpatialTapGesture()
                    .onEnded { event in
                        guard isPinPlacementActive else { return }
                        addBlueprintPin(at: event.location, within: subjectRect, for: current)
                    }
            )
            .background(
                Color.clear.preference(
                    key: BlueprintPlaneFrameKey.self,
                    value: geo.frame(in: .named("blueprintStage"))
                )
            )
        }
    }

    private var blueprintReticleGridCanvas: some View {
        Canvas { ctx, size in
            let step: CGFloat = 36
            var grid = Path()
            var x: CGFloat = step
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            ctx.stroke(
                grid,
                with: .color(palette.borderHairline.opacity(palette.isDark ? 0.24 : 0.36)),
                style: StrokeStyle(lineWidth: 0.5)
            )
        }
    }

    private func fittedSubjectRect(in planeSize: CGSize, image: NSImage?) -> CGRect {
        let insetBounds = CGRect(origin: .zero, size: planeSize).insetBy(
            dx: min(28, planeSize.width * 0.08),
            dy: min(34, planeSize.height * 0.10)
        )
        guard insetBounds.width > 16, insetBounds.height > 16 else {
            return CGRect(origin: .zero, size: planeSize)
        }
        guard let img = image, img.size.width > 1, img.size.height > 1 else {
            let w = min(insetBounds.width * 0.72, 260)
            let h = min(insetBounds.height * 0.76, 310)
            return CGRect(
                x: insetBounds.midX - w * 0.5,
                y: insetBounds.midY - h * 0.5,
                width: max(w, 60),
                height: max(h, 60)
            )
        }

        let imgAspect = img.size.width / img.size.height
        let boxAspect = insetBounds.width / insetBounds.height
        let fitW: CGFloat
        let fitH: CGFloat
        if imgAspect > boxAspect {
            fitW = insetBounds.width
            fitH = insetBounds.width / imgAspect
        } else {
            fitH = insetBounds.height
            fitW = insetBounds.height * imgAspect
        }
        return CGRect(
            x: insetBounds.midX - fitW * 0.5,
            y: insetBounds.midY - fitH * 0.5,
            width: fitW,
            height: fitH
        )
    }

    /// Full-width Canvas drawing crisp `0.75pt` brushed champagne-gold leader lines and diamond anchors (`◆`)
    /// from each `SpatialDetailPin`'s `(u, v)` coordinate on the central garment plane out to its Left or Right Margin Card.
    private func blueprintGoldLeadersCanvas(pins: [SpatialDetailPin], activePinId: String?) -> some View {
        Canvas { ctx, stageSize in
            guard garmentPlaneFrame.width > 20, garmentPlaneFrame.height > 20 else { return }
            let localSubject = fittedSubjectRect(in: garmentPlaneFrame.size, image: heroImage)
            let stageSubject = localSubject.offsetBy(dx: garmentPlaneFrame.minX, dy: garmentPlaneFrame.minY)

            let leftOrdered = pins.filter { $0.marginSide == .left }.sorted { $0.v < $1.v }
            let rightOrdered = pins.filter { $0.marginSide == .right }.sorted { $0.v < $1.v }

            for pin in pins {
                let isSelected = (pin.id == activePinId)
                let anchorX = stageSubject.minX + CGFloat(pin.u) * stageSubject.width
                let anchorY = stageSubject.minY + CGFloat(pin.v) * stageSubject.height
                let anchorPt = CGPoint(x: anchorX, y: anchorY)

                let cardEdgePt: CGPoint = {
                    if let cardRect = pinCardFrames[pin.id] {
                        return pin.marginSide == .left
                            ? CGPoint(x: cardRect.maxX + 2, y: cardRect.midY)
                            : CGPoint(x: cardRect.minX - 2, y: cardRect.midY)
                    }
                    // Fallback before first preference pass
                    if pin.marginSide == .left {
                        let idx = leftOrdered.firstIndex(where: { $0.id == pin.id }) ?? 0
                        return CGPoint(x: 276, y: 82 + CGFloat(idx) * 94)
                    } else {
                        let idx = rightOrdered.firstIndex(where: { $0.id == pin.id }) ?? 0
                        return CGPoint(x: max(stageSize.width - 276, stageSubject.maxX + 20), y: 82 + CGFloat(idx) * 94)
                    }
                }()

                let landingShelf: CGFloat = pin.marginSide == .left ? 16 : -16
                let elbowPt = CGPoint(x: cardEdgePt.x + landingShelf, y: cardEdgePt.y)

                var leader = Path()
                leader.move(to: anchorPt)
                leader.addLine(to: elbowPt)
                leader.addLine(to: cardEdgePt)

                ctx.stroke(
                    leader,
                    with: .color(palette.accentGold.opacity(isSelected ? 0.98 : 0.62)),
                    style: StrokeStyle(
                        lineWidth: isSelected ? 1.15 : 0.75,
                        lineCap: .square,
                        lineJoin: .miter
                    )
                )

                // Margin card edge terminal tick
                var terminal = Path()
                terminal.move(to: CGPoint(x: cardEdgePt.x, y: cardEdgePt.y - 3.5))
                terminal.addLine(to: CGPoint(x: cardEdgePt.x, y: cardEdgePt.y + 3.5))
                ctx.stroke(
                    terminal,
                    with: .color(palette.accentGold.opacity(isSelected ? 1.0 : 0.68)),
                    style: StrokeStyle(lineWidth: 1.0)
                )

                // Outer selection diamond halo
                if isSelected {
                    let h: CGFloat = 8.5
                    var halo = Path()
                    halo.move(to: CGPoint(x: anchorPt.x, y: anchorPt.y - h))
                    halo.addLine(to: CGPoint(x: anchorPt.x + h, y: anchorPt.y))
                    halo.addLine(to: CGPoint(x: anchorPt.x, y: anchorPt.y + h))
                    halo.addLine(to: CGPoint(x: anchorPt.x - h, y: anchorPt.y))
                    halo.closeSubpath()
                    ctx.stroke(
                        halo,
                        with: .color(palette.accentGold.opacity(0.85)),
                        style: StrokeStyle(lineWidth: 0.85)
                    )
                }

                // Brushed Champagne-Gold Diamond Anchor (◆)
                let r: CGFloat = isSelected ? 4.8 : 3.8
                var diamond = Path()
                diamond.move(to: CGPoint(x: anchorPt.x, y: anchorPt.y - r))
                diamond.addLine(to: CGPoint(x: anchorPt.x + r, y: anchorPt.y))
                diamond.addLine(to: CGPoint(x: anchorPt.x, y: anchorPt.y + r))
                diamond.addLine(to: CGPoint(x: anchorPt.x - r, y: anchorPt.y))
                diamond.closeSubpath()
                ctx.fill(diamond, with: .color(palette.accentGold))
            }
        }
    }

    // MARK: - Inline 4× Optical Weave Loupe & Selected Pin Specification Editor

    private func inlineOpticalLoupeAndPinEditorStrip(
        for current: ItemRecord,
        dossier: ItemSpatialDossier,
        pin: SpatialDetailPin
    ) -> some View {
        let cur = current.financials.currency

        return HStack(alignment: .center, spacing: 22) {
            // 4× Optical Weave Loupe Inspecting (pin.u, pin.v)
            opticalWeaveLoupeAperture(for: current, pin: pin)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(width: 1, height: 124)

            // Inline Specification & Alteration Work-Order Editor
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("SELECTED CALLOUT SPECIFICATION")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.4)
                        .foregroundStyle(palette.accentGold)

                    Text(String(format: "UV (%.3f, %.3f)", pin.u, pin.v))
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)

                    Spacer()

                    // Kind Toggle: Craft vs Alteration
                    HStack(spacing: 3) {
                        pinKindPillButton(title: "Craft Detail", kind: .craft)
                        pinKindPillButton(title: "Tailor / Cobbler Alteration", kind: .alteration)
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))

                    // Margin Column Side Toggle
                    HStack(spacing: 2) {
                        pinSideButton(label: "← Left", side: .left)
                        pinSideButton(label: "Right →", side: .right)
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Callout Title")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                        TextField("e.g. Hand-Rolled Milanese Buttonhole", text: $draftPinTitle)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.85))
                            .onSubmit {
                                commitDraftEdits(onto: pin, in: dossier, currency: cur)
                            }
                    }
                    .frame(width: 250)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Bench / Tailor Instructions")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                        TextField("Stitching pitch, hem allowance, or cobbler sole specification…", text: $draftPinNote)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.body)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.85))
                            .onSubmit {
                                commitDraftEdits(onto: pin, in: dossier, currency: cur)
                            }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Est. Alteration (\(cur.isoCode))")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                        TextField("Optional", text: $draftPinCostText)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(width: 112)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.85))
                            .onSubmit {
                                commitDraftEdits(onto: pin, in: dossier, currency: cur)
                            }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        commitDraftEdits(onto: pin, in: dossier, currency: cur)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("Save Specification")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.accentGold))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        deleteBlueprintPin(id: pin.id, from: dossier)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "trash")
                                .font(.system(size: 10.5))
                            Text("Delete Pin")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.dangerCrimson)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.dangerCrimson.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.dangerCrimson.opacity(0.28), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(palette.surfaceElevated.opacity(palette.isDark ? 0.92 : 0.96))
    }

    private func pinKindPillButton(title: String, kind: DetailPinKind) -> some View {
        let active = draftPinKind == kind
        return Button {
            draftPinKind = kind
        } label: {
            Text(title)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(active ? palette.inkPrimary : palette.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(active ? palette.surfaceElevated : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(active ? palette.accentGold.opacity(0.55) : Color.clear, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
    }

    private func pinSideButton(label: String, side: DetailPinMarginSide) -> some View {
        let active = draftPinSide == side
        return Button {
            draftPinSide = side
        } label: {
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(active ? palette.accentGold : palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(active ? palette.surfaceElevated : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func opticalWeaveLoupeAperture(for current: ItemRecord, pin: SpatialDetailPin) -> some View {
        let cropped = croppedOpticalLoupeImage(u: pin.u, v: pin.v)

        return HStack(spacing: 12) {
            ZStack {
                if let loupeNS = cropped {
                    Image(nsImage: loupeNS)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 118, height: 118)
                        .overlay(
                            lightingEnv.temperatureTint
                                .blendMode(.softLight)
                        )
                } else {
                    // 4× Micro-Surface Shader Weave Lens when piece has no raster photograph yet
                    Rectangle()
                        .fill(primarySwatchColor)
                        .frame(width: 118, height: 118)
                        .atelierMaterialSwatch(
                            fabricType: current.material.fabricType,
                            sheen: current.material.sheen,
                            roughness: current.material.roughness,
                            lightOffset: lightingEnv.lightVectorOffset
                        )
                }

                // Optical Reticle Crosshair & Millimeter Graduation Ring
                Canvas { ctx, sz in
                    let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                    var crosshair = Path()
                    crosshair.move(to: CGPoint(x: c.x - 16, y: c.y))
                    crosshair.addLine(to: CGPoint(x: c.x - 4, y: c.y))
                    crosshair.move(to: CGPoint(x: c.x + 4, y: c.y))
                    crosshair.addLine(to: CGPoint(x: c.x + 16, y: c.y))
                    crosshair.move(to: CGPoint(x: c.x, y: c.y - 16))
                    crosshair.addLine(to: CGPoint(x: c.x, y: c.y - 4))
                    crosshair.move(to: CGPoint(x: c.x, y: c.y + 4))
                    crosshair.addLine(to: CGPoint(x: c.x, y: c.y + 16))

                    ctx.stroke(
                        crosshair,
                        with: .color(palette.accentGold.opacity(0.92)),
                        style: StrokeStyle(lineWidth: 0.85)
                    )

                    let ringRect = CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)
                    ctx.stroke(
                        Path(ellipseIn: ringRect),
                        with: .color(palette.accentGold.opacity(0.45)),
                        style: StrokeStyle(lineWidth: 0.65, dash: [2, 2])
                    )
                }
                .allowsHitTesting(false)
            }
            .frame(width: 118, height: 118)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                palette.accentGold,
                                palette.accentGold.opacity(0.45),
                                palette.accentGold
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.8
                    )
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.14), radius: 10, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("4.0× WEAVE LOUPE")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.3)
                    .foregroundStyle(palette.accentGold)

                Text(current.material.fabricType.displayLabel)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                Text(String(format: "Anchor (%.0f%%, %.0f%%)", pin.u * 100, pin.v * 100))
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkSecondary)

                Text(cropped != nil ? "4× Optical Crop" : "4× Surface Shader")
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkTertiary)
            }
            .frame(width: 124, alignment: .leading)
        }
    }

    private func croppedOpticalLoupeImage(u: Float, v: Float) -> NSImage? {
        guard let source = loupeSourceImage ?? heroImage,
              let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let imgW = CGFloat(cg.width)
        let imgH = CGFloat(cg.height)
        guard imgW >= 16, imgH >= 16 else { return nil }

        // 4× optical zoom crops 25% of the garment plate dimension centered at normalized (u, v)
        let windowSide = max(24.0, min(imgW, imgH) * 0.25)
        let centerX = CGFloat(min(max(u, 0.0), 1.0)) * imgW
        let centerY = CGFloat(min(max(v, 0.0), 1.0)) * imgH

        let cropX = min(max(centerX - windowSide * 0.5, 0.0), max(0.0, imgW - windowSide))
        let cropY = min(max(centerY - windowSide * 0.5, 0.0), max(0.0, imgH - windowSide))
        let cropRect = CGRect(
            x: cropX.rounded(.down),
            y: cropY.rounded(.down),
            width: min(windowSide, imgW).rounded(.down),
            height: min(windowSide, imgH).rounded(.down)
        )

        guard cropRect.width >= 8,
              cropRect.height >= 8,
              let subCG = cg.cropping(to: cropRect) else {
            return nil
        }
        return NSImage(cgImage: subCG, size: NSSize(width: subCG.width, height: subCG.height))
    }

    private func emptyBlueprintPinFooter(for current: ItemRecord) -> some View {
        HStack {
            Text("No blueprint pins recorded on this folio. Activate \"+ Pin Detail\" above and click anywhere on the garment plane to anchor a craft or alteration callout.")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
            Spacer()
            Button("+ Pin Center Detail") {
                let fallbackRect = CGRect(x: 0, y: 0, width: 100, height: 100)
                addBlueprintPin(at: CGPoint(x: 42, y: 46), within: fallbackRect, for: current)
            }
            .buttonStyle(.plain)
            .font(AtelierTypography.captionMedium)
            .foregroundStyle(palette.accentGold)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(palette.surfaceElevated)
    }

    // MARK: - Pin Mutation Helpers

    private func selectPin(_ pin: SpatialDetailPin?) {
        selectedPinId = pin?.id
        guard let pin else { return }
        draftPinTitle = pin.title
        draftPinNote = pin.note
        draftPinKind = pin.kind
        draftPinSide = pin.marginSide
        if let minor = pin.alterationCostMinor, minor > 0 {
            let major = liveItem.financials.currency.minorToMajor(minor)
            draftPinCostText = liveItem.financials.currency == .jpy
                ? String(format: "%.0f", major)
                : String(format: "%.2f", major)
        } else {
            draftPinCostText = ""
        }
    }

    private func addBlueprintPin(at localPoint: CGPoint, within subjectRect: CGRect, for current: ItemRecord) {
        let safeW = max(subjectRect.width, 1.0)
        let safeH = max(subjectRect.height, 1.0)
        let rawU = Float((localPoint.x - subjectRect.minX) / safeW)
        let rawV = Float((localPoint.y - subjectRect.minY) / safeH)
        let clampedU = min(max(rawU, 0.04), 0.96)
        let clampedV = min(max(rawV, 0.04), 0.96)
        let side: DetailPinMarginSide = clampedU < 0.5 ? .left : .right

        var updated = liveDossier
        let ordinal = updated.detailPins.count + 1
        let newPin = SpatialDetailPin(
            id: "pin-\(current.id)-\(UUID().uuidString.prefix(8))",
            u: clampedU,
            v: clampedV,
            z: 0.03,
            marginSide: side,
            kind: .craft,
            title: "Detail Specification #\(ordinal)",
            note: "\(current.material.fabricType.displayLabel) construction & tolerance check",
            alterationCostMinor: nil,
            macroAssetHash: nil
        )
        updated.detailPins.append(newPin)
        isPinPlacementActive = false
        store.saveItemDossier(updated)
        selectPin(newPin)
    }

    private func commitDraftEdits(
        onto pin: SpatialDetailPin,
        in dossier: ItemSpatialDossier,
        currency: CurrencyCode
    ) {
        var updated = dossier
        guard let idx = updated.detailPins.firstIndex(where: { $0.id == pin.id }) else { return }

        let cleanTitle = draftPinTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = draftPinNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedCostMinor: Int64? = {
            let cleanCost = draftPinCostText
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: currency.symbol, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanCost.isEmpty, let major = Double(cleanCost), major > 0 else { return nil }
            return currency.majorToMinor(major)
        }()

        updated.detailPins[idx].title = cleanTitle.isEmpty ? "Untitled Specification" : cleanTitle
        updated.detailPins[idx].note = cleanNote
        updated.detailPins[idx].kind = draftPinKind
        updated.detailPins[idx].marginSide = draftPinSide
        updated.detailPins[idx].alterationCostMinor = parsedCostMinor

        store.saveItemDossier(updated)
        store.presentToast("Updated callout \"\(updated.detailPins[idx].title)\"")
    }

    private func deleteBlueprintPin(id: String, from dossier: ItemSpatialDossier) {
        var updated = dossier
        updated.detailPins.removeAll { $0.id == id }
        store.saveItemDossier(updated)
        selectPin(updated.detailPins.first)
    }

    // =========================================================================
    // MARK: - Mode B: Vernier Fit Tolerance & Caliper Scales
    // =========================================================================

    private struct VernierDimensionComparison: Identifiable {
        let id: String
        let label: String
        let garmentMm: Float?
        let benchmarkMm: Float?
        let idealEaseRangeMm: ClosedRange<Float>
        let maxScaleSpanMm: Float

        var deltaMm: Float? {
            guard let g = garmentMm, let b = benchmarkMm else { return nil }
            return g - b
        }

        var sartorialVerdict: String {
            guard let d = deltaMm else { return "Awaiting Benchmark" }
            if d < idealEaseRangeMm.lowerBound {
                return "Sculpted"
            } else if d <= (idealEaseRangeMm.lowerBound + idealEaseRangeMm.upperBound) * 0.5 {
                return "Tailored Ease"
            } else if d <= idealEaseRangeMm.upperBound {
                return "Classic Drape"
            } else {
                return "Relaxed Overlayer"
            }
        }
    }

    private func matchingSizingProfile(for category: GarmentCategory) -> SizingProfile? {
        if let exact = store.sizes.first(where: { $0.category == category }) {
            return exact
        }
        if category == .tailoring || category == .outerwear || category == .knitwear {
            return store.sizes.first(where: { $0.category == .shirts })
        }
        return nil
    }

    private func vernierComparisons(
        for current: ItemRecord,
        measurements: GarmentMeasurements?,
        profile: SizingProfile?
    ) -> [VernierDimensionComparison] {
        switch current.category {
        case .trousers:
            return [
                VernierDimensionComparison(id: "waist", label: "Waistband Circumference", garmentMm: measurements?.waistMm, benchmarkMm: profile?.waistMm, idealEaseRangeMm: 8...28, maxScaleSpanMm: 60),
                VernierDimensionComparison(id: "rise", label: "Front Rise", garmentMm: measurements?.riseMm, benchmarkMm: profile?.riseMm, idealEaseRangeMm: -4...14, maxScaleSpanMm: 45),
                VernierDimensionComparison(id: "thigh", label: "Thigh Circumference", garmentMm: measurements?.thighMm, benchmarkMm: profile?.thighMm, idealEaseRangeMm: 12...42, maxScaleSpanMm: 70),
                VernierDimensionComparison(id: "inseam", label: "Inseam Length", garmentMm: measurements?.inseamMm, benchmarkMm: profile?.inseamMm, idealEaseRangeMm: -6...12, maxScaleSpanMm: 50),
                VernierDimensionComparison(id: "hem", label: "Hem / Turn-Up Opening", garmentMm: measurements?.hemMm, benchmarkMm: profile?.hemMm, idealEaseRangeMm: -5...15, maxScaleSpanMm: 45)
            ]
        case .footwear:
            return [
                VernierDimensionComparison(id: "footLength", label: "Internal Last Length", garmentMm: measurements?.footLengthMm, benchmarkMm: profile?.footLengthMm, idealEaseRangeMm: 4...14, maxScaleSpanMm: 30),
                VernierDimensionComparison(id: "ballGirth", label: "Forefoot Ball Girth", garmentMm: measurements?.ballGirthMm, benchmarkMm: profile?.ballGirthMm, idealEaseRangeMm: 1...8, maxScaleSpanMm: 26),
                VernierDimensionComparison(id: "instepGirth", label: "Instep Saddle Girth", garmentMm: measurements?.instepGirthMm, benchmarkMm: profile?.instepGirthMm, idealEaseRangeMm: 1...8, maxScaleSpanMm: 26),
                VernierDimensionComparison(id: "heelWidth", label: "Heel Cup Seat Width", garmentMm: measurements?.heelWidthMm, benchmarkMm: profile?.heelWidthMm, idealEaseRangeMm: 0...4, maxScaleSpanMm: 20)
            ]
        case .outerwear, .tailoring:
            return [
                VernierDimensionComparison(id: "chest", label: "Chest Circumference", garmentMm: measurements?.chestMm, benchmarkMm: profile?.chestMm, idealEaseRangeMm: 35...95, maxScaleSpanMm: 130),
                VernierDimensionComparison(id: "shoulder", label: "Point-to-Point Shoulder", garmentMm: measurements?.shoulderMm, benchmarkMm: profile?.shoulderMm, idealEaseRangeMm: 4...22, maxScaleSpanMm: 50),
                VernierDimensionComparison(id: "sleeve", label: "Crown-to-Cuff Sleeve", garmentMm: measurements?.sleeveMm, benchmarkMm: profile?.sleeveMm, idealEaseRangeMm: 4...20, maxScaleSpanMm: 50),
                VernierDimensionComparison(id: "length", label: "Collar-Seam Back Length", garmentMm: measurements?.lengthMm, benchmarkMm: profile?.lengthMm, idealEaseRangeMm: 0...45, maxScaleSpanMm: 80)
            ]
        default:
            return [
                VernierDimensionComparison(id: "chest", label: "Chest Circumference", garmentMm: measurements?.chestMm, benchmarkMm: profile?.chestMm, idealEaseRangeMm: 18...65, maxScaleSpanMm: 100),
                VernierDimensionComparison(id: "shoulder", label: "Shoulder Yoke Width", garmentMm: measurements?.shoulderMm, benchmarkMm: profile?.shoulderMm, idealEaseRangeMm: 2...16, maxScaleSpanMm: 45),
                VernierDimensionComparison(id: "sleeve", label: "Sleeve Length", garmentMm: measurements?.sleeveMm, benchmarkMm: profile?.sleeveMm, idealEaseRangeMm: 0...14, maxScaleSpanMm: 45),
                VernierDimensionComparison(id: "length", label: "Back Length", garmentMm: measurements?.lengthMm, benchmarkMm: profile?.lengthMm, idealEaseRangeMm: -8...25, maxScaleSpanMm: 65)
            ]
        }
    }

    private func vernierFitToleranceStage(for current: ItemRecord) -> some View {
        let dossier = liveDossier
        let profile = matchingSizingProfile(for: current.category)
        let comparisons = vernierComparisons(for: current, measurements: dossier.measurements, profile: profile)
        let recordedComparisons = comparisons.filter { $0.garmentMm != nil || $0.benchmarkMm != nil }

        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Header Summary Banner
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PRECISION VERNIER FIT TOLERANCE · MILLIMETER CALIPER LEDGER")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.5)
                            .foregroundStyle(palette.accentGold)

                        Text(
                            profile != nil
                                ? "Calibrated against your \"\(profile!.label)\" anatomical profile (\(profile!.value))."
                                : "No \(current.category.displayLabel.lowercased()) anatomical profile recorded yet in Fit & Tailor—record garment dimensions below."
                        )
                        .font(AtelierTypography.serifItalic(size: 15))
                        .foregroundStyle(palette.inkSecondary)
                    }

                    Spacer()

                    Text("STAMPED \(current.sizeLabel.isEmpty ? "BESPOKE" : current.sizeLabel.uppercased())")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }

                // Footwear Heritage Last Geometry Prediction Matrix (when category == .footwear)
                if current.category == .footwear {
                    heritageLastFitVernierSection(for: current, dossier: dossier, profile: profile)
                    hairlineDivider
                }

                // Precision Vernier Caliper Scales
                VStack(alignment: .leading, spacing: 16) {
                    if recordedComparisons.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Awaiting Garment Millimeter Measurements")
                                .font(AtelierTypography.cardTitle)
                                .foregroundStyle(palette.inkPrimary)
                            Text("Open \"Record Garment Dimensions (mm)\" below to enter flat-lay or cobbler caliper measurements and render live Vernier ease scales.")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
                    } else {
                        ForEach(comparisons) { comp in
                            vernierCaliperRow(comparison: comp)
                        }
                    }
                }

                hairlineDivider

                // Collapsible "Record Garment Dimensions (mm)" Editor
                collapsibleGarmentDimensionsEditor(for: current, dossier: dossier)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
        }
    }

    private func vernierCaliperRow(comparison: VernierDimensionComparison) -> some View {
        let verdict = comparison.sartorialVerdict
        let verdictColor: Color = {
            guard let delta = comparison.deltaMm else { return palette.inkTertiary }
            if delta < 0 {
                return palette.dangerCrimson
            } else if verdict == "Tailored Ease" || verdict == "Classic Drape" {
                return palette.accentGold
            }
            return palette.inkPrimary
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(comparison.label)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)

                Spacer()

                HStack(spacing: 14) {
                    if let g = comparison.garmentMm {
                        Text(String(format: "Piece %.0f mm", g))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkPrimary)
                    } else {
                        Text("Piece — mm")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                    }

                    if let b = comparison.benchmarkMm {
                        Text(String(format: "Profile %.0f mm", b))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkSecondary)
                    }

                    if let delta = comparison.deltaMm {
                        Text(String(format: "%+.1f mm", delta))
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(verdictColor)
                    }

                    Text(verdict.uppercased())
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.2)
                        .foregroundStyle(verdictColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(verdictColor.opacity(palette.isDark ? 0.16 : 0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.5)
                                .strokeBorder(verdictColor.opacity(0.38), lineWidth: 0.75)
                        )
                }
            }

            vernierCaliperScaleCanvas(
                deltaMm: comparison.deltaMm,
                idealRange: comparison.idealEaseRangeMm,
                spanMm: comparison.maxScaleSpanMm
            )
            .frame(height: 50)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    /// Custom vector Precision Vernier Caliper Scale with 1mm / 5mm / 10mm graduations,
    /// optimal ease gold band, and brushed champagne-gold diamond indicator (`◆`).
    private func vernierCaliperScaleCanvas(
        deltaMm: Float?,
        idealRange: ClosedRange<Float>,
        spanMm: Float
    ) -> some View {
        Canvas { ctx, size in
            let padX: CGFloat = 22
            let trackW = max(size.width - padX * 2, 40)
            let baselineY: CGFloat = 24
            let safeSpan = CGFloat(max(spanMm, 10))

            func xForDelta(_ mm: CGFloat) -> CGPoint {
                let clamped = min(max(mm, -safeSpan), safeSpan)
                let norm = (clamped + safeSpan) / (2.0 * safeSpan)
                return CGPoint(x: padX + norm * trackW, y: baselineY)
            }

            // Ideal tailored ease band
            let idealStart = xForDelta(CGFloat(idealRange.lowerBound)).x
            let idealEnd = xForDelta(CGFloat(idealRange.upperBound)).x
            let bandRect = CGRect(
                x: min(idealStart, idealEnd),
                y: 8,
                width: max(abs(idealEnd - idealStart), 2),
                height: 28
            )
            ctx.fill(
                Path(roundedRect: bandRect, cornerRadius: 2),
                with: .color(palette.accentGold.opacity(palette.isDark ? 0.14 : 0.11))
            )

            // Main caliper datum horizontal rule
            var mainRule = Path()
            mainRule.move(to: CGPoint(x: padX, y: baselineY))
            mainRule.addLine(to: CGPoint(x: padX + trackW, y: baselineY))
            ctx.stroke(
                mainRule,
                with: .color(palette.borderStrong),
                style: StrokeStyle(lineWidth: 0.85)
            )

            // Millimeter graduation ticks
            let stepMm: Int = spanMm > 80 ? 5 : (spanMm > 40 ? 2 : 1)
            let maxInt = Int(spanMm.rounded())
            var mm = -maxInt
            while mm <= maxInt {
                let pt = xForDelta(CGFloat(mm))
                let isZero = (mm == 0)
                let isMajor = (mm % 10 == 0)
                let isMedium = (mm % 5 == 0)
                let tickH: CGFloat = isZero ? 14 : (isMajor ? 10 : (isMedium ? 6.5 : 4))

                var tick = Path()
                tick.move(to: CGPoint(x: pt.x, y: baselineY - tickH))
                tick.addLine(to: CGPoint(x: pt.x, y: baselineY + (isMajor ? 4 : 2)))
                ctx.stroke(
                    tick,
                    with: .color(isZero ? palette.accentGold : (isMajor ? palette.inkSecondary : palette.inkTertiary.opacity(0.65))),
                    style: StrokeStyle(lineWidth: isZero ? 1.15 : 0.7)
                )

                let labelStride = spanMm > 80 ? 20 : 10
                if mm % labelStride == 0 {
                    let labelStr = mm == 0 ? "0 mm" : String(format: "%+d", mm)
                    ctx.draw(
                        Text(labelStr)
                            .font(AtelierTypography.mono(size: 9, weight: isZero ? .medium : .regular))
                            .foregroundColor(isZero ? palette.accentGold : palette.inkTertiary),
                        at: CGPoint(x: pt.x, y: baselineY + 14),
                        anchor: .center
                    )
                }
                mm += stepMm
            }

            // Brushed-Gold Vernier Diamond Indicator (◆) & Vernier Sub-Ticks
            if let delta = deltaMm {
                let indicatorPt = xForDelta(CGFloat(delta))

                // Lower Vernier Vernier-nonius sub-scale ticks around indicator
                var vernierSub = Path()
                for offset in -4...4 where offset != 0 {
                    let subX = indicatorPt.x + CGFloat(offset) * 3.6
                    if subX >= padX && subX <= padX + trackW {
                        vernierSub.move(to: CGPoint(x: subX, y: baselineY + 1))
                        vernierSub.addLine(to: CGPoint(x: subX, y: baselineY + 5.5))
                    }
                }
                ctx.stroke(
                    vernierSub,
                    with: .color(palette.accentGold.opacity(0.62)),
                    style: StrokeStyle(lineWidth: 0.7)
                )

                let r: CGFloat = 5.4
                var diamond = Path()
                diamond.move(to: CGPoint(x: indicatorPt.x, y: baselineY - r - 2))
                diamond.addLine(to: CGPoint(x: indicatorPt.x + r, y: baselineY - 2))
                diamond.addLine(to: CGPoint(x: indicatorPt.x, y: baselineY + r - 2))
                diamond.addLine(to: CGPoint(x: indicatorPt.x - r, y: baselineY - 2))
                diamond.closeSubpath()

                ctx.fill(diamond, with: .color(palette.accentGold))
                ctx.stroke(diamond, with: .color(palette.canvas), style: StrokeStyle(lineWidth: 0.85))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(palette.surfaceInset.opacity(0.68))
        )
    }

    // MARK: - Footwear Heritage Last Vernier Predictor

    @ViewBuilder
    private func heritageLastFitVernierSection(
        for current: ItemRecord,
        dossier: ItemSpatialDossier,
        profile: SizingProfile?
    ) -> some View {
        let lasts = store.listHeritageLasts()
        let resolvedTargetId: String = {
            if !selectedTargetLastId.isEmpty, lasts.contains(where: { $0.lastId == selectedTargetLastId }) {
                return selectedTargetLastId
            }
            if let ref = dossier.measurements?.referenceLastId, lasts.contains(where: { $0.lastId == ref }) {
                return ref
            }
            if let makerMatch = lasts.first(where: { current.brand.localizedCaseInsensitiveContains($0.maker) }) {
                return makerMatch.lastId
            }
            return lasts.first?.lastId ?? ""
        }()
        let benchmarkLastId = profile?.benchmarkLastId ?? lasts.first?.lastId ?? resolvedTargetId
        let benchmarkSizeLabel = (profile?.value.isEmpty == false ? profile!.value : nil)
            ?? (current.sizeLabel.isEmpty ? "UK 8.5 E" : current.sizeLabel)
        let prediction: LastFitPrediction? = resolvedTargetId.isEmpty ? nil : store.predictHeritageLastFit(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkSizeLabel,
            targetLastId: resolvedTargetId,
            footLengthMm: dossier.measurements?.footLengthMm ?? profile?.footLengthMm,
            ballGirthMm: dossier.measurements?.ballGirthMm ?? profile?.ballGirthMm
        )

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("HERITAGE SHOEMAKING LAST GEOMETRY")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                if !lasts.isEmpty {
                    Menu {
                        ForEach(lasts, id: \.lastId) { spec in
                            Button {
                                selectedTargetLastId = spec.lastId
                                var updated = dossier
                                var m = updated.measurements ?? emptyGarmentMeasurements()
                                m.referenceLastId = spec.lastId
                                updated.measurements = m
                                store.saveItemDossier(updated)
                            } label: {
                                Text("\(spec.maker) — \(spec.lastName) (\(spec.toeShape))")
                            }
                        }
                    } label: {
                        let activeSpec = lasts.first(where: { $0.lastId == resolvedTargetId })
                        HStack(spacing: 6) {
                            Text(activeSpec.map { "\($0.maker) · \($0.lastName)" } ?? "Select Reference Last")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(palette.accentGold)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.85))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if let prediction {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("RECOMMENDED STAMP")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkTertiary)
                        Text(prediction.recommendedSizeLabel)
                            .font(AtelierTypography.monographTitle)
                            .foregroundStyle(palette.accentGold)
                    }

                    Rectangle()
                        .fill(palette.borderHairline)
                        .frame(width: 1, height: 36)

                    ForEach(prediction.zones, id: \.zoneName) { zone in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(zone.zoneName.uppercased())
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(1.0)
                                    .foregroundStyle(palette.inkSecondary)
                                Text(String(format: "%+.1f mm", zone.deltaMm))
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(palette.accentGold)
                            }
                            Text(lastVerdictSartorialLabel(zone.verdict))
                                .font(AtelierTypography.bodyMedium)
                                .foregroundStyle(palette.inkPrimary)
                            Text(zone.note)
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkTertiary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.goldHairline, lineWidth: 0.85))
            }
        }
    }

    private func lastVerdictSartorialLabel(_ verdict: FitZoneVerdict) -> String {
        switch verdict {
        case .tight: return "Sculpted"
        case .tailoredIdeal: return "Tailored Ease"
        case .relaxedLoose: return "Classic Drape"
        }
    }

    // MARK: - Collapsible "Record Garment Dimensions (mm)" Editor

    private func collapsibleGarmentDimensionsEditor(
        for current: ItemRecord,
        dossier: ItemSpatialDossier
    ) -> some View {
        DisclosureGroup(isExpanded: $isDimensionsEditorExpanded) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Enter flat-lay or internal caliper dimensions in millimeters (`mm`). Circumferences (chest, waist, thigh, girths) are stored full-round.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button(showAllMeasurementFields ? "Category Fields Only" : "Show All 13 Zones") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showAllMeasurementFields.toggle()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.accentGold)
                }
                .padding(.top, 8)

                let columns = [
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14)
                ]

                LazyVGrid(columns: columns, spacing: 12) {
                    if showAllMeasurementFields || ![GarmentCategory.trousers, .footwear].contains(current.category) {
                        mmField(label: "Chest (mm)", text: $dimChestText, placeholder: "1080")
                        mmField(label: "Shoulder (mm)", text: $dimShoulderText, placeholder: "465")
                        mmField(label: "Sleeve (mm)", text: $dimSleeveText, placeholder: "645")
                        mmField(label: "Back Length (mm)", text: $dimLengthText, placeholder: "765")
                    }

                    if showAllMeasurementFields || current.category == .trousers || current.category == .tailoring {
                        mmField(label: "Waist (mm)", text: $dimWaistText, placeholder: "865")
                    }

                    if showAllMeasurementFields || current.category == .trousers {
                        mmField(label: "Front Rise (mm)", text: $dimRiseText, placeholder: "295")
                        mmField(label: "Thigh (mm)", text: $dimThighText, placeholder: "630")
                        mmField(label: "Inseam (mm)", text: $dimInseamText, placeholder: "787")
                        mmField(label: "Hem Opening (mm)", text: $dimHemText, placeholder: "205")
                    }

                    if showAllMeasurementFields || current.category == .footwear {
                        mmField(label: "Foot Length (mm)", text: $dimFootLengthText, placeholder: "276")
                        mmField(label: "Ball Girth (mm)", text: $dimBallGirthText, placeholder: "250")
                        mmField(label: "Instep Girth (mm)", text: $dimInstepGirthText, placeholder: "254")
                        mmField(label: "Heel Width (mm)", text: $dimHeelWidthText, placeholder: "67")
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        saveGarmentDimensions(into: dossier)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("Save Garment Dimensions (mm)")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.accentGold))
                    }
                    .buttonStyle(.plain)

                    if dossier.measurements != nil {
                        Button("Clear Recorded Dimensions") {
                            var cleared = dossier
                            cleared.measurements = nil
                            store.saveItemDossier(cleared)
                            populateDimensionDraftFields(from: nil)
                            store.presentToast("Cleared garment dimensions")
                        }
                        .buttonStyle(.plain)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkTertiary)
                    }

                    Spacer()
                }
            }
            .padding(.top, 4)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "ruler")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.accentGold)
                Text("Record Garment Dimensions (mm)")
                    .font(AtelierTypography.bodyMedium)
                    .foregroundStyle(palette.inkPrimary)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceElevated))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func mmField(label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.85))
        }
    }

    private func emptyGarmentMeasurements() -> GarmentMeasurements {
        GarmentMeasurements(
            chestMm: nil,
            shoulderMm: nil,
            sleeveMm: nil,
            lengthMm: nil,
            waistMm: nil,
            riseMm: nil,
            thighMm: nil,
            inseamMm: nil,
            hemMm: nil,
            footLengthMm: nil,
            ballGirthMm: nil,
            instepGirthMm: nil,
            heelWidthMm: nil,
            referenceLastId: nil
        )
    }

    private func parseOptionalMm(_ raw: String) -> Float? {
        let trimmed = raw.replacingOccurrences(of: "mm", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let v = Float(trimmed), v > 0 else { return nil }
        return v
    }

    private func formatOptionalMm(_ value: Float?) -> String {
        guard let v = value else { return "" }
        return v.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", v)
            : String(format: "%.1f", v)
    }

    private func populateDimensionDraftFields(from m: GarmentMeasurements?) {
        dimChestText = formatOptionalMm(m?.chestMm)
        dimShoulderText = formatOptionalMm(m?.shoulderMm)
        dimSleeveText = formatOptionalMm(m?.sleeveMm)
        dimLengthText = formatOptionalMm(m?.lengthMm)
        dimWaistText = formatOptionalMm(m?.waistMm)
        dimRiseText = formatOptionalMm(m?.riseMm)
        dimThighText = formatOptionalMm(m?.thighMm)
        dimInseamText = formatOptionalMm(m?.inseamMm)
        dimHemText = formatOptionalMm(m?.hemMm)
        dimFootLengthText = formatOptionalMm(m?.footLengthMm)
        dimBallGirthText = formatOptionalMm(m?.ballGirthMm)
        dimInstepGirthText = formatOptionalMm(m?.instepGirthMm)
        dimHeelWidthText = formatOptionalMm(m?.heelWidthMm)
        selectedTargetLastId = m?.referenceLastId ?? ""
    }

    private func saveGarmentDimensions(into dossier: ItemSpatialDossier) {
        let recorded = GarmentMeasurements(
            chestMm: parseOptionalMm(dimChestText),
            shoulderMm: parseOptionalMm(dimShoulderText),
            sleeveMm: parseOptionalMm(dimSleeveText),
            lengthMm: parseOptionalMm(dimLengthText),
            waistMm: parseOptionalMm(dimWaistText),
            riseMm: parseOptionalMm(dimRiseText),
            thighMm: parseOptionalMm(dimThighText),
            inseamMm: parseOptionalMm(dimInseamText),
            hemMm: parseOptionalMm(dimHemText),
            footLengthMm: parseOptionalMm(dimFootLengthText),
            ballGirthMm: parseOptionalMm(dimBallGirthText),
            instepGirthMm: parseOptionalMm(dimInstepGirthText),
            heelWidthMm: parseOptionalMm(dimHeelWidthText),
            referenceLastId: selectedTargetLastId.isEmpty ? dossier.measurements?.referenceLastId : selectedTargetLastId
        )
        var updated = dossier
        updated.measurements = recorded
        store.saveItemDossier(updated)
        store.presentToast("Recorded millimeter dimensions for \"\(liveItem.name)\"")
    }

    // =========================================================================
    // MARK: - 4. Chapter III — III · House & Cloth (Editorial Monograph & Seal)
    // =========================================================================

    private func chapterThreeHouseAndClothStage(for current: ItemRecord) -> some View {
        let dossier = liveDossier
        let maker = store.maker(for: current)
        let mill = store.mill(for: current)

        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // Editorial Monograph Masthead
                VStack(alignment: .leading, spacing: 8) {
                    Text("CHAPTER III · HOUSE, CLOTH & ARCHIVAL PROVENANCE")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.7)
                        .foregroundStyle(palette.accentGold)

                    Text("Origin Monograph — \(current.name)")
                        .font(AtelierTypography.folioDisplayTitle)
                        .foregroundStyle(palette.inkPrimary)

                    Text("Workshop lineage, raw cloth or tannery provenance, surface patina evolution, and Touch ID cryptographic archival seal.")
                        .font(AtelierTypography.serifItalic(size: 15.5))
                        .foregroundStyle(palette.inkSecondary)
                }

                // Two-Column Magazine Monograph: Benchmaker House & Material Mill
                HStack(alignment: .top, spacing: 24) {
                    houseMonographColumn(for: current, dossier: dossier, maker: maker)
                        .frame(maxWidth: .infinity)

                    clothMillMonographColumn(for: current, dossier: dossier, mill: mill)
                        .frame(maxWidth: .infinity)
                }

                // Embedded Chrono-Patina Timeline, 120fps Brass Curtain & ΔE2000 Heatmap
                VStack(alignment: .leading, spacing: 12) {
                    ChronoPatinaSectionView(item: current, store: store)
                }
                .padding(24)
                .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: false)

                // Engraved 24k Champagne Gold Archival Provenance Seal
                archivalProvenanceGoldSealSection(for: current)
            }
            .frame(maxWidth: 1080)
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
    }

    private func houseMonographColumn(
        for current: ItemRecord,
        dossier: ItemSpatialDossier,
        maker: MakerRecord?
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("THE HOUSE & BENCH WORKSHOP")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                Menu {
                    Button {
                        var updated = dossier
                        updated.makerId = nil
                        store.saveItemDossier(updated)
                    } label: {
                        HStack {
                            Text("Auto-Match from Brand (\(current.brand))")
                            if dossier.makerId == nil {
                                Image(systemName: "checkmark")
                            }
                        }
                    }

                    if !store.makers.isEmpty {
                        Divider()
                        ForEach(store.makers, id: \.id) { candidate in
                            Button {
                                var updated = dossier
                                updated.makerId = candidate.id
                                store.saveItemDossier(updated)
                                store.presentToast("Linked house \"\(candidate.name)\"")
                            } label: {
                                HStack {
                                    Text("\(candidate.name) — \(candidate.workshopCity), \(candidate.country)")
                                    if maker?.id == candidate.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(maker == nil ? "Link House" : "Change House")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.accentGold)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.accentGold)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if let maker {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(maker.name)
                            .font(AtelierTypography.monographTitle)
                            .foregroundStyle(palette.inkPrimary)
                        Spacer()
                        if let founded = maker.foundedYear {
                            Text("EST. \(founded)")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("\(maker.workshopCity), \(maker.country)")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                        Text("·")
                            .foregroundStyle(palette.inkTertiary)
                        Text(String(format: "%.3f°N, %.3f°E", maker.coord.lat, maker.coord.lon))
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                    }

                    if !maker.specialty.isEmpty {
                        Text(maker.specialty)
                            .font(AtelierTypography.serifItalic(size: 15.5))
                            .foregroundStyle(palette.inkPrimary)
                    }

                    Rectangle()
                        .fill(palette.goldHairline)
                        .frame(height: 0.75)

                    Text(maker.heritageStory)
                        .font(AtelierTypography.serif(size: 14.5, weight: .regular, relativeTo: .body))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    if !maker.signatureLasts.isEmpty {
                        HStack(spacing: 6) {
                            Text("SIGNATURE LASTS & CUTS:")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(palette.inkTertiary)
                            Text(maker.signatureLasts.joined(separator: " · "))
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkPrimary)
                        }
                        .padding(.top, 4)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(current.brand.isEmpty ? "Independent Sartorial Workshop" : current.brand)
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)

                    Text("Select a benchmaker or tailoring house from the archive picker above to attach geographic coordinates, founding lineage, and workshop notes onto this folio.")
                        .font(AtelierTypography.serif(size: 14.5, weight: .regular, relativeTo: .body))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(3.5)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: false)
    }

    private func clothMillMonographColumn(
        for current: ItemRecord,
        dossier: ItemSpatialDossier,
        mill: MaterialMillRecord?
    ) -> some View {
        let stops = resolvedPaletteStops

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("THE MILL & TANNERY CLOTH")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.4)
                    .foregroundStyle(palette.accentGold)

                Spacer()

                Menu {
                    Button {
                        var updated = dossier
                        updated.millId = nil
                        store.saveItemDossier(updated)
                    } label: {
                        HStack {
                            Text("Auto-Infer from Cloth (\(current.material.fabricType.displayLabel))")
                            if dossier.millId == nil {
                                Image(systemName: "checkmark")
                            }
                        }
                    }

                    if !store.materialMills.isEmpty {
                        Divider()
                        ForEach(store.materialMills, id: \.id) { candidate in
                            Button {
                                var updated = dossier
                                updated.millId = candidate.id
                                store.saveItemDossier(updated)
                                store.presentToast("Linked mill \"\(candidate.name)\"")
                            } label: {
                                HStack {
                                    Text("\(candidate.name) — \(candidate.region), \(candidate.country)")
                                    if mill?.id == candidate.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(mill == nil ? "Link Mill / Tannery" : "Change Mill")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.accentGold)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(palette.accentGold)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            if let mill {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(mill.name)
                            .font(AtelierTypography.monographTitle)
                            .foregroundStyle(palette.inkPrimary)
                        Spacer()
                        if let founded = mill.foundedYear {
                            Text("EST. \(founded)")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("\(mill.region), \(mill.country)")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                        if let weight = mill.weightSpec, !weight.isEmpty {
                            Text("·")
                                .foregroundStyle(palette.inkTertiary)
                            Text(weight)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                        }
                    }

                    if !mill.materialSpecialty.isEmpty {
                        Text(mill.materialSpecialty)
                            .font(AtelierTypography.serifItalic(size: 15.5))
                            .foregroundStyle(palette.inkPrimary)
                    }

                    Rectangle()
                        .fill(palette.goldHairline)
                        .frame(height: 0.75)

                    Text(mill.heritageNote)
                        .font(AtelierTypography.serif(size: 14.5, weight: .regular, relativeTo: .body))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(current.material.fabricType.displayLabel)
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)

                    Text("Link a heritage weaver or tannery from the picker above to document fibre origin, finishing water source, and cloth weight.")
                        .font(AtelierTypography.serif(size: 14.5, weight: .regular, relativeTo: .body))
                        .foregroundStyle(palette.inkSecondary)
                        .lineSpacing(3.5)
                }
            }

            // Live Tactile Cloth Swatch & Extracted Chromatic Stops
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(primarySwatchColor)
                    .frame(width: 28, height: 28)
                    .atelierMaterialSwatch(
                        fabricType: current.material.fabricType,
                        sheen: current.material.sheen,
                        roughness: current.material.roughness,
                        lightOffset: lightingEnv.lightVectorOffset
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.accentGold.opacity(0.55), lineWidth: 0.75)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(current.material.colorName) · \(current.material.fabricType.displayLabel)")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                    if let fiber = current.material.fiberComposition, !fiber.isEmpty {
                        Text(fiber)
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkSecondary)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(OklchColorEngine.color(from: stop))
                            .frame(width: 14, height: 14)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2)
                                    .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                            )
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: false)
    }

    // MARK: - Engraved Gold Archival Provenance Seal (.atelierBrushedGoldSheen)

    private func archivalProvenanceGoldSealSection(for current: ItemRecord) -> some View {
        let proof = store.liveItemProvenanceProof(for: current.id)
        let isVerified = (proof?.verified == true)
        let leafCount = proof?.leafHashes.count ?? 0
        let rootHex = proof?.merkleRootBlake3 ?? "unavailable"

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 18) {
                // Engraved 24k Brushed Gold Medallion Seal
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    palette.accentGold.opacity(palette.isDark ? 0.34 : 0.24),
                                    palette.accentGold.opacity(palette.isDark ? 0.16 : 0.11)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .atelierBrushedGoldSheen(lightOffset: lightingEnv.lightVectorOffset)
                        .frame(width: 66, height: 66)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(palette.accentGold.opacity(0.78), lineWidth: 1)
                        )

                    Image(systemName: isVerified ? "checkmark.seal.fill" : "seal")
                        .font(.system(size: 25, weight: .light))
                        .foregroundStyle(palette.accentGold)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("ARCHIVAL PROVENANCE SEAL")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.6)
                            .foregroundStyle(palette.accentGold)

                        if isVerified {
                            Text("VERIFIED")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.statusVerdigris)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 2.5)
                                        .fill(palette.statusVerdigris.opacity(0.14))
                                )
                        }
                    }

                    Text(
                        isVerified
                            ? "Authenticated via Touch ID Secure Enclave Ed25519 Signature"
                            : "Content-Addressed Archival Ledger (\(leafCount) media & specification plate\(leafCount == 1 ? "" : "s"))"
                    )
                    .font(AtelierTypography.monographTitle)
                    .foregroundStyle(palette.inkPrimary)

                    if let signedMs = proof?.signedAtMs, isVerified {
                        Text("Sealed \(AtelierStore.formattedTodayLabel(from: signedMs)) · Tamper-evident BLAKE3 Merkle tree")
                            .font(AtelierTypography.serifItalic(size: 14))
                            .foregroundStyle(palette.inkSecondary)
                    } else {
                        Text("Stamp a cryptographic hardware-backed provenance seal prior to insurance export or peer archive transfer.")
                            .font(AtelierTypography.serifItalic(size: 14))
                            .foregroundStyle(palette.inkSecondary)
                    }
                }

                Spacer()

                // Touch ID Hardware Signing Button with Brushed Gold Sheen
                Button {
                    runTouchIdProvenanceSigning(for: current)
                } label: {
                    HStack(spacing: 7) {
                        if isSigningProvenance {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "touchid")
                                .font(.system(size: 14, weight: .medium))
                        }
                        Text(isVerified ? "Re-Seal with Touch ID" : "Seal with Touch ID")
                            .font(AtelierTypography.captionMedium)
                    }
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(palette.accentGold)
                            .atelierBrushedGoldSheen(lightOffset: lightingEnv.lightVectorOffset)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isSigningProvenance || proof == nil)
            }

            if let err = provenanceErrorMessage {
                Text(err)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.dangerCrimson)
            }

            Rectangle()
                .fill(palette.goldHairline)
                .frame(height: 0.75)

            // Optional "Inspect Ed25519 Cryptographic Seal" DisclosureGroup tucking away raw hex digests
            DisclosureGroup(isExpanded: $isCryptoSealExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("BLAKE3 MERKLE ROOT (32-BYTE DIGEST)")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.inkTertiary)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(rootHex, forType: .string)
                            store.presentToast("Copied BLAKE3 Merkle root digest")
                        } label: {
                            Label("Copy Digest", systemImage: "doc.on.doc")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.accentGold)
                        }
                        .buttonStyle(.plain)
                    }

                    Text(rootHex)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkPrimary)
                        .textSelection(.enabled)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))

                    if let pubKey = proof?.signerPublicKeyHex, !pubKey.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ED25519 SIGNER PUBLIC KEY")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(palette.inkTertiary)
                            Text(pubKey)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkSecondary)
                                .textSelection(.enabled)
                        }
                    }

                    if let sig = proof?.signatureEd25519Hex, !sig.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ED25519 SIGNATURE HEX")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(palette.inkTertiary)
                            Text(sig)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                    }

                    if let leaves = proof?.leafHashes, !leaves.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("CONTENT-ADDRESSED MERKLE LEAVES (\(leaves.count))")
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(palette.inkTertiary)

                            ForEach(Array(leaves.enumerated()), id: \.offset) { idx, leaf in
                                HStack(spacing: 8) {
                                    Text(String(format: "#%02d", idx + 1))
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.accentGold)
                                    Text(leaf)
                                        .font(AtelierTypography.folioIndex)
                                        .foregroundStyle(palette.inkSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                Text("Inspect Ed25519 Cryptographic Seal")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkSecondary)
            }
        }
        .padding(24)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: isVerified)
        .overlay(
            AtelierGoldRegistrationCorners(length: 10, lineWidth: 1.0, inset: 6, opacity: 0.85)
        )
    }

    // MARK: - Async Media Loading, Touch ID Enclave & File Pickers

    private func synchronizeInitialDossierState() {
        let dossier = liveDossier
        selectPin(dossier.detailPins.first)
        populateDimensionDraftFields(from: dossier.measurements)
        isDimensionsEditorExpanded = (dossier.measurements == nil)
    }

    private func loadGarmentPlates(for current: ItemRecord) async {
        guard let asset = current.primaryMediaAsset else {
            heroImage = nil
            loupeSourceImage = nil
            return
        }
        async let primaryLoad = store.loadThumbnail(for: asset, preferredWidthPx: 1200)
        async let loupeLoad = store.loadThumbnail(for: asset, preferredWidthPx: 2048)
        let (loadedHero, loadedLoupe) = await (primaryLoad, loupeLoad)
        guard !Task.isCancelled else { return }
        heroImage = loadedHero
        loupeSourceImage = loadedLoupe ?? loadedHero
    }

    private func runTouchIdProvenanceSigning(for current: ItemRecord) {
        isSigningProvenance = true
        provenanceErrorMessage = nil

        Task { @MainActor in
            do {
                _ = try await store.signAndVerifyItemProvenanceWithTouchId(for: current)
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

    private func pickDirect3DModelFile(for current: ItemRecord) {
        let panel = NSOpenPanel()
        panel.title = "Attach 3D Heritage Turntable Asset (.usdz, .obj, .scn)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var allowed: [UTType] = [.usdz, .sceneKitScene]
        if let objType = UTType(filenameExtension: "obj") { allowed.append(objType) }
        if let daeType = UTType(filenameExtension: "dae") { allowed.append(daeType) }
        panel.allowedContentTypes = allowed

        if panel.runModal() == .OK, let url = panel.url {
            if url.pathExtension.lowercased() == "usdz" {
                store.attachTurntable3DModel(to: current.id, usdzFileURL: url)
                isShowing3DTurntable = true
            } else {
                Task { @MainActor in
                    await store.reconstructAndAttachTurntable3D(to: current.id, inputURL: url)
                    isShowing3DTurntable = true
                }
            }
        }
    }
}
