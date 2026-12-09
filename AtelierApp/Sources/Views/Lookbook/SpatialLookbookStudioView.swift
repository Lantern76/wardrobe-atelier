import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Studio Lighting Kelvin Presets

public enum StudioKelvinPreset: Int, CaseIterable, Identifiable, Sendable {
    case warmAtelier = 4200
    case northLightStudio = 5200
    case crispDaylight = 6000

    public var id: Int { rawValue }
    public var kelvin: Int { rawValue }

    public var displayLabel: String {
        switch self {
        case .warmAtelier: return "4200K Warm Atelier"
        case .northLightStudio: return "5200K North-Light Studio"
        case .crispDaylight: return "6000K Crisp Daylight"
        }
    }

    public var shortBadge: String {
        "\(rawValue)K"
    }

    public var ambientOverlayTint: Color {
        switch self {
        case .warmAtelier:
            return Color(.displayP3, red: 0.99, green: 0.89, blue: 0.72).opacity(0.085)
        case .northLightStudio:
            return Color.clear
        case .crispDaylight:
            return Color(.displayP3, red: 0.82, green: 0.91, blue: 1.0).opacity(0.075)
        }
    }
}

// MARK: - Live Editable Spatial Cutting-Table Layer

private struct EditableSpatialLayer: Identifiable, Equatable, Sendable {
    let id: UUID
    var itemId: String
    var zIndex: Int32
    var x: Float
    var y: Float
    var scale: Float
    var rotationDeg: Float
    var relitAssetHash: String?
    var transientRelitURL: URL?

    init(
        id: UUID = UUID(),
        itemId: String,
        zIndex: Int32,
        x: Float,
        y: Float,
        scale: Float = 1.0,
        rotationDeg: Float = 0.0,
        relitAssetHash: String? = nil,
        transientRelitURL: URL? = nil
    ) {
        self.id = id
        self.itemId = itemId
        self.zIndex = zIndex
        self.x = x
        self.y = y
        self.scale = scale
        self.rotationDeg = rotationDeg
        self.relitAssetHash = relitAssetHash
        self.transientRelitURL = transientRelitURL
    }

    func toCoreLayer(normalizedZ: Int32) -> SpatialCanvasLayer {
        SpatialCanvasLayer(
            itemId: itemId,
            zIndex: normalizedZ,
            x: x,
            y: y,
            scale: scale,
            rotationDeg: rotationDeg,
            relitAssetHash: relitAssetHash
        )
    }
}

// MARK: - 120fps Infinite 2.5D Savile Row Linen Cutting-Table Spatial Lookbook Studio

public struct SpatialLookbookStudioView: View {
    @ObservedObject public var store: AtelierStore
    @ObservedObject private var packManager = ModelPackManager.shared
    @Environment(\.atelierPalette) private var palette

    // Virtual Reference Cutting-Table Dimensions (normalized [0..1] maps across 880x580 focal platen, unbounded beyond)
    private static let referenceTableWidth: CGFloat = 880
    private static let referenceTableHeight: CGFloat = 580
    private static let magneticGridPitchPt: CGFloat = 24

    // Closet Picker Drawer State
    @State private var isClosetRailExpanded: Bool = true
    @State private var pickerCategoryFilter: GarmentCategory? = nil
    @State private var pickerSearchText: String = ""
    @State private var includeInTransitInPicker: Bool = true

    // Active Cutting-Table Ensemble State
    @State private var activeOutfitId: String? = nil
    @State private var outfitNameDraft: String = ""
    @State private var layers: [EditableSpatialLayer] = []
    @State private var selectedLayerId: UUID? = nil

    // 120fps Infinite Viewport Pan, Zoom & Magnetic Editorial Grid State
    @State private var canvasZoom: CGFloat = 1.0
    @State private var gestureBaseZoom: CGFloat = 1.0
    @State private var canvasPan: CGSize = .zero
    @State private var gestureBasePan: CGSize = .zero
    @State private var isMagneticGridEnabled: Bool = true
    @State private var activeSnapGuideX: CGFloat? = nil
    @State private var activeSnapGuideY: CGFloat? = nil

    // Studio Relighting State
    @State private var selectedKelvinPreset: StudioKelvinPreset = .northLightStudio
    @State private var isHarmonizingLight: Bool = false
    @State private var lastRelightSummary: String? = nil
    @State private var relitImageOverrides: [String: NSImage] = [:]

    public init(store: AtelierStore) {
        self.store = store
    }

    private var orderedLayers: [EditableSpatialLayer] {
        layers.sorted { lhs, rhs in
            if lhs.zIndex != rhs.zIndex { return lhs.zIndex < rhs.zIndex }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var selectedLayerIndex: Int? {
        guard let selId = selectedLayerId else { return nil }
        return layers.firstIndex(where: { $0.id == selId })
    }

    private var pickerCandidateItems: [ItemRecord] {
        let query = pickerSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.items.filter { item in
            let allowedStatus: Bool = item.status == .owned || (includeInTransitInPicker && item.status == .inTransit)
            guard allowedStatus else { return false }
            if let cat = pickerCategoryFilter, item.category != cat { return false }
            if !query.isEmpty {
                let hay = "\(item.name) \(item.brand) \(item.material.colorName) \(item.category.displayLabel)".lowercased()
                if !hay.contains(query) { return false }
            }
            return true
        }
    }

    private var tier2Ready: Bool {
        packManager.state(for: .tier2).isAvailableForExecution
    }

    public var body: some View {
        VStack(spacing: 0) {
            studioTopToolbar
            Divider().overlay(palette.borderHairline)

            HStack(spacing: 0) {
                if isClosetRailExpanded {
                    closetGarmentPickerRail
                        .frame(width: 248)
                    Divider().overlay(palette.borderHairline)
                }

                cuttingTableViewport
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().overlay(palette.borderHairline)

                layerStackAndTransformInspector
                    .frame(width: 274)
            }
            .frame(minHeight: 500)

            Divider().overlay(palette.borderHairline)

            savedEnsemblesMiniatureGallery
        }
        .background(palette.canvas)
        .onAppear {
            bootstrapInitialEnsembleIfEmpty()
        }
    }

    // MARK: - Top Studio Bar (Harmonize Studio Light, Magnetic Grid, View Controls & Persistence)

    private var studioTopToolbar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    isClosetRailExpanded.toggle()
                }
            } label: {
                Label(isClosetRailExpanded ? "Hide Rail" : "Closet Rail", systemImage: "sidebar.leading")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            // Magnetic Editorial Grid Snapping Toggle (24pt)
            Button {
                isMagneticGridEnabled.toggle()
                activeSnapGuideX = nil
                activeSnapGuideY = nil
                AtelierHaptics.drawerTransition()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isMagneticGridEnabled ? "grid.circle.fill" : "grid")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isMagneticGridEnabled ? palette.accentLeather : palette.inkSecondary)
                    Text("24pt Magnetic Grid")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isMagneticGridEnabled ? palette.accentLeather.opacity(0.13) : palette.surfaceInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isMagneticGridEnabled ? palette.accentLeather.opacity(0.45) : palette.borderHairline, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button {
                autoArrangeEditorialFlatLay()
            } label: {
                Label("Auto-Arrange Flat-Lay", systemImage: "rectangle.3.group")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(layers.isEmpty)

            // Zoom & Reset View Controls
            HStack(spacing: 4) {
                Button {
                    setZoom(canvasZoom - 0.15)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                Text(String(format: "%.0f%%", canvasZoom * 100.0))
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkPrimary)
                    .frame(width: 42)

                Button {
                    setZoom(canvasZoom + 0.15)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)

                Button("Reset View") {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        canvasZoom = 1.0
                        gestureBaseZoom = 1.0
                        canvasPan = .zero
                        gestureBasePan = .zero
                    }
                }
                .buttonStyle(.plain)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.accentNavy)
                .padding(.horizontal, 6)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))

            Spacer(minLength: 8)

            // Studio Lighting Harmonizer Bar (4200K / 5200K / 6000K + Tier-2 Badge)
            harmonizeStudioLightBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surfaceElevated)
    }

    private var harmonizeStudioLightBar: some View {
        HStack(spacing: 8) {
            // Tier-2 Intelligence Badge
            HStack(spacing: 4) {
                Circle()
                    .fill(tier2Ready ? palette.statusEmerald : palette.accentLeather)
                    .frame(width: 6.5, height: 6.5)
                Text(tier2Ready ? "TIER 2 RELIGHT" : "TIER 2 · KELVIN")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(tier2Ready ? palette.statusEmerald : palette.accentLeather)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill((tier2Ready ? palette.statusEmerald : palette.accentLeather).opacity(0.12))
            )

            Picker("", selection: $selectedKelvinPreset) {
                ForEach(StudioKelvinPreset.allCases) { preset in
                    Text(preset.displayLabel).tag(preset)
                }
            }
            .labelsHidden()
            .frame(width: 175)

            Button {
                Task { @MainActor in
                    await performStudioLightHarmonization()
                }
            } label: {
                HStack(spacing: 5) {
                    if isHarmonizingLight {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    Text(isHarmonizingLight ? "Harmonizing…" : "Harmonize Studio Light")
                        .font(AtelierTypography.captionMedium)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
            }
            .buttonStyle(.plain)
            .disabled(layers.isEmpty || isHarmonizingLight)
        }
    }

    // MARK: - Left Closet Garment Picker Drawer (`Owned` + `In Transit` Preview)

    private var closetGarmentPickerRail: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("CLOSET CUTOUT RAIL")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Toggle("In Transit", isOn: $includeInTransitInPicker)
                        .toggleStyle(.checkbox)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.inkTertiary)
                    TextField("Filter pieces…", text: $pickerSearchText)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        categoryChip(label: "All", category: nil)
                        ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                            categoryChip(label: cat.displayLabel, category: cat)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            Divider().overlay(palette.borderHairline)

            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(pickerCandidateItems, id: \.id) { piece in
                        ClosetRailGarmentRow(
                            store: store,
                            item: piece,
                            countOnTable: layers.filter { $0.itemId == piece.id }.count,
                            onDropToTable: {
                                appendGarmentToCuttingTable(piece)
                            }
                        )
                    }
                }
                .padding(10)
            }
        }
        .background(palette.surfaceElevated)
    }

    private func categoryChip(label: String, category: GarmentCategory?) -> some View {
        let isSelected = pickerCategoryFilter == category
        return Button {
            pickerCategoryFilter = category
        } label: {
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(isSelected ? palette.canvas : palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(isSelected ? palette.inkPrimary : palette.surfaceInset))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Center 120fps Infinite 2.5D Savile Row Linen Cutting-Table Viewport

    private var cuttingTableViewport: some View {
        GeometryReader { geo in
            let viewW = max(geo.size.width, 100)
            let viewH = max(geo.size.height, 100)
            let tableOriginX = (viewW - Self.referenceTableWidth * canvasZoom) * 0.5 + canvasPan.width
            let tableOriginY = (viewH - Self.referenceTableHeight * canvasZoom) * 0.5 + canvasPan.height

            ZStack(alignment: .topLeading) {
                // 1. Woven Savile Row Drafting Linen, Architectural Ruler Ticks & 24pt Magnetic Grid
                SavileRowLinenCuttingTableBackdrop(
                    zoom: canvasZoom,
                    tableOrigin: CGPoint(x: tableOriginX, y: tableOriginY),
                    referenceSize: CGSize(width: Self.referenceTableWidth, height: Self.referenceTableHeight),
                    showMagneticGrid: isMagneticGridEnabled,
                    gridPitch: Self.magneticGridPitchPt,
                    snapGuideX: activeSnapGuideX,
                    snapGuideY: activeSnapGuideY
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedLayerId = nil
                }
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .onChanged { value in
                            canvasPan = CGSize(
                                width: gestureBasePan.width + value.translation.width,
                                height: gestureBasePan.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            gestureBasePan = canvasPan
                        }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { factor in
                            guard selectedLayerId == nil else { return }
                            canvasZoom = min(max(gestureBaseZoom * factor, 0.40), 2.50)
                        }
                        .onEnded { _ in
                            gestureBaseZoom = canvasZoom
                        }
                )

                // 2. Ambient Harmonized Kelvin Studio Tint
                selectedKelvinPreset.ambientOverlayTint
                    .allowsHitTesting(false)

                // 3. Z-Ordered 2.5D Garment Cutout Layers with Elevation-Responsive Directional Contact Shadows
                ForEach(Array(orderedLayers.enumerated()), id: \.element.id) { elevationRank, layer in
                    if let item = store.items.first(where: { $0.id == layer.itemId }) {
                        let tablePtX = CGFloat(layer.x) * Self.referenceTableWidth
                        let tablePtY = CGFloat(layer.y) * Self.referenceTableHeight
                        let screenX = tableOriginX + tablePtX * canvasZoom
                        let screenY = tableOriginY + tablePtY * canvasZoom

                        SpatialCuttingTableLayerNode(
                            store: store,
                            item: item,
                            layer: layer,
                            elevationRank: elevationRank,
                            canvasZoom: canvasZoom,
                            isSelected: selectedLayerId == layer.id,
                            relitOverrideImage: relitImageOverrides[item.id],
                            onSelect: {
                                selectedLayerId = layer.id
                            },
                            onDragTableDelta: { startNormX, startNormY, screenTranslation in
                                handleLayerDrag(
                                    layerId: layer.id,
                                    startNormX: startNormX,
                                    startNormY: startNormY,
                                    screenDelta: screenTranslation
                                )
                            },
                            onDragEnded: {
                                activeSnapGuideX = nil
                                activeSnapGuideY = nil
                            },
                            onScaleChanged: { newScale in
                                updateLayer(id: layer.id) { $0.scale = min(max(newScale, 0.30), 2.80) }
                            },
                            onRotationChanged: { newRotDeg in
                                updateLayer(id: layer.id) { $0.rotationDeg = newRotDeg }
                            },
                            onBringForward: { shiftLayerZ(id: layer.id, delta: 1) },
                            onSendBackward: { shiftLayerZ(id: layer.id, delta: -1) },
                            onBringToFront: { moveLayerToExtremeZ(id: layer.id, toFront: true) },
                            onSendToBack: { moveLayerToExtremeZ(id: layer.id, toFront: false) },
                            onRemove: { removeLayer(id: layer.id) }
                        )
                        .position(x: screenX, y: screenY)
                    }
                }

                // 4. Empty Cutting-Table Prompt or Relight Telemetry Pill
                if layers.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "scissors")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(palette.inkTertiary)
                        Text("Savile Row Cutting Table")
                            .font(AtelierTypography.editorialTitle)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Click pieces in the Closet Cutout Rail on the left to layer unlimited garments, pinch-to-scale, two-finger rotate, and harmonize studio lighting.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .padding(24)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(palette.surfaceElevated.opacity(0.90))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 1)
                    )
                    .position(x: viewW * 0.5, y: viewH * 0.5)
                    .allowsHitTesting(false)
                }

                if let relightMsg = lastRelightSummary {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accentLeather)
                        Text(relightMsg)
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.inkPrimary)
                        Button {
                            lastRelightSummary = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(palette.inkTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(palette.surfaceElevated.opacity(0.94)))
                    .overlay(Capsule().strokeBorder(palette.borderStrong, lineWidth: 1))
                    .padding(.leading, 36)
                    .padding(.top, 34)
                }
            }
            .clipped()
            .dropDestination(for: String.self) { droppedItemIds, location in
                var addedAny = false
                for rawId in droppedItemIds {
                    if let item = store.items.first(where: { $0.id == rawId }) {
                        let tableX = Float(((location.x - tableOriginX) / canvasZoom) / Self.referenceTableWidth)
                        let tableY = Float(((location.y - tableOriginY) / canvasZoom) / Self.referenceTableHeight)
                        appendGarmentToCuttingTable(item, atNormalizedPoint: CGPoint(x: CGFloat(tableX), y: CGFloat(tableY)))
                        addedAny = true
                    }
                }
                return addedAny
            }
        }
    }

    // MARK: - Right Inspector: Ensemble Saving, Selected Layer Transform & Z-Order Stack

    private var layerStackAndTransformInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Ensemble Name, Save & 1-Click Wear Actions
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("ACTIVE ENSEMBLE")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button("Clear Table") {
                        layers.removeAll()
                        selectedLayerId = nil
                        activeOutfitId = nil
                        outfitNameDraft = ""
                        lastRelightSummary = nil
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkTertiary)
                    .disabled(layers.isEmpty)
                }

                TextField("Ensemble title (e.g. Savile Flannel & Cordovan)…", text: $outfitNameDraft)
                    .textFieldStyle(.plain)
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))

                HStack(spacing: 6) {
                    Button {
                        saveEnsembleToVault(asNewCopy: false)
                    } label: {
                        Label(activeOutfitId == nil ? "Save Ensemble" : "Update", systemImage: "bookmark.fill")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentLeather))
                    }
                    .buttonStyle(.plain)
                    .disabled(layers.isEmpty)

                    if activeOutfitId != nil {
                        Button {
                            saveEnsembleToVault(asNewCopy: true)
                        } label: {
                            Text("Save Copy")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    logWearForCurrentTable()
                } label: {
                    Label("Log Outfit Wear (\(Set(layers.map(\.itemId)).count) pieces)", systemImage: "plus.circle.fill")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
                .disabled(layers.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            Divider().overlay(palette.borderHairline)

            // Selected Layer Precision Controls (Scale Slider, Rotation Dial & Z-Ordering)
            if let idx = selectedLayerIndex {
                selectedLayerControlsSection(index: idx)
                Divider().overlay(palette.borderHairline)
            }

            // Z-Index Layer Stack Inspector (Top-to-Bottom)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Z-INDEX LAYER STACK (\(layers.count))")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.5)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                }
                .padding(.horizontal, 14)

                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(orderedLayers.reversed()) { layer in
                            if let item = store.items.first(where: { $0.id == layer.itemId }) {
                                layerStackRow(layer: layer, item: item)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
        .background(palette.surfaceElevated)
    }

    private func selectedLayerControlsSection(index: Int) -> some View {
        let layer = layers[index]
        let itemName = store.items.first(where: { $0.id == layer.itemId })?.name ?? "Selected Garment"

        let scaleBinding = Binding<Double>(
            get: { Double(layers[index].scale) },
            set: { layers[index].scale = Float($0) }
        )
        let rotBinding = Binding<Double>(
            get: { Double(layers[index].rotationDeg) },
            set: { layers[index].rotationDeg = Float($0) }
        )

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(itemName)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Spacer()
                Button {
                    removeLayer(id: layer.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.dangerCrimson)
                }
                .buttonStyle(.plain)
            }

            // Scale Slider
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Scale")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Text(String(format: "%.2fx", layer.scale))
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                }
                Slider(value: scaleBinding, in: 0.35...2.40)
                    .tint(palette.accentLeather)
            }

            // Rotation Dial & Slider
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Rotation")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Spacer()
                    Button("0°") {
                        layers[index].rotationDeg = 0
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.accentNavy)

                    Text(String(format: "%+.0f°", layer.rotationDeg))
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(width: 42, alignment: .trailing)
                }

                HStack(spacing: 8) {
                    BrassRotationDialKnob(angleDeg: rotBinding)
                        .frame(width: 28, height: 28)
                    Slider(value: rotBinding, in: -180.0...180.0)
                        .tint(palette.accentNavy)
                }
            }

            // Z-Index Ordering Buttons
            HStack(spacing: 6) {
                Button {
                    shiftLayerZ(id: layer.id, delta: 1)
                } label: {
                    Label("Forward", systemImage: "square.2.layers.3d.top.filled")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)

                Button {
                    shiftLayerZ(id: layer.id, delta: -1)
                } label: {
                    Label("Backward", systemImage: "square.2.layers.3d.bottom.filled")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
    }

    private func layerStackRow(layer: EditableSpatialLayer, item: ItemRecord) -> some View {
        let isSelected = selectedLayerId == layer.id

        return HStack(spacing: 8) {
            Circle()
                .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Text("z\(layer.zIndex) · \(item.category.displayLabel)")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)
            }

            Spacer()

            Button {
                shiftLayerZ(id: layer.id, delta: 1)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)

            Button {
                shiftLayerZ(id: layer.id, delta: -1)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSecondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? palette.accentLeather.opacity(0.14) : palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? palette.accentLeather : palette.borderHairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedLayerId = layer.id
        }
    }

    // MARK: - Bottom Gallery: Miniature Editorial Flat-Lay Cards & 1-Click "Log Outfit Wear"

    private var savedEnsemblesMiniatureGallery: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SAVED SPATIAL ENSEMBLES (\(store.outfits.count)) · MINIATURE FLAT-LAY ARCHIVE")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button {
                    activeOutfitId = nil
                    outfitNameDraft = ""
                    layers.removeAll()
                    selectedLayerId = nil
                    AtelierHaptics.drawerTransition()
                } label: {
                    Label("New Blank Cutting Table", systemImage: "plus")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            if store.outfits.isEmpty {
                Text("Save a multi-layer flat-lay composition above to build your clickable ensemble archive.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.outfits, id: \.id) { outfit in
                            MiniatureEditorialFlatLayCard(
                                store: store,
                                outfit: outfit,
                                isActiveOnTable: activeOutfitId == outfit.id,
                                onLoadToTable: {
                                    loadSavedOutfitOntoTable(outfit)
                                },
                                onLogOutfitWear: {
                                    store.logSavedOutfitWear(outfitId: outfit.id)
                                },
                                onDeleteOutfit: {
                                    if activeOutfitId == outfit.id {
                                        activeOutfitId = nil
                                    }
                                    store.deleteOutfit(id: outfit.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
        }
        .background(palette.surfaceElevated)
    }

    // MARK: - Layer Manipulation, Snapping, Harmonization & Persistence Logic

    private func bootstrapInitialEnsembleIfEmpty() {
        guard layers.isEmpty else { return }
        if let firstSaved = store.outfits.first {
            loadSavedOutfitOntoTable(firstSaved, announceToast: false)
        } else {
            let initialItems = Array(pickerCandidateItems.prefix(4))
            for item in initialItems {
                appendGarmentToCuttingTable(item)
            }
            if !layers.isEmpty {
                autoArrangeEditorialFlatLay(announceHaptic: false)
            }
        }
    }

    private func setZoom(_ target: CGFloat) {
        let clamped = min(max(target, 0.40), 2.50)
        canvasZoom = clamped
        gestureBaseZoom = clamped
    }

    private func appendGarmentToCuttingTable(_ item: ItemRecord, atNormalizedPoint point: CGPoint? = nil) {
        let maxZ = (layers.map(\.zIndex).max() ?? -1) + 1
        let count = layers.count
        let defaultX = Float(0.28 + Double(count % 4) * 0.15)
        let defaultY = Float(0.26 + Double((count / 2) % 3) * 0.22)

        let nx = point.map { Float($0.x) } ?? defaultX
        let ny = point.map { Float($0.y) } ?? defaultY

        let newLayer = EditableSpatialLayer(
            itemId: item.id,
            zIndex: maxZ,
            x: nx,
            y: ny,
            scale: 1.0,
            rotationDeg: 0.0
        )
        layers.append(newLayer)
        selectedLayerId = newLayer.id
        AtelierHaptics.drawerTransition()
    }

    private func handleLayerDrag(
        layerId: UUID,
        startNormX: Float,
        startNormY: Float,
        screenDelta: CGSize
    ) {
        guard let idx = layers.firstIndex(where: { $0.id == layerId }) else { return }
        let startTableX = CGFloat(startNormX) * Self.referenceTableWidth
        let startTableY = CGFloat(startNormY) * Self.referenceTableHeight

        var targetTableX = startTableX + screenDelta.width / max(canvasZoom, 0.1)
        var targetTableY = startTableY + screenDelta.height / max(canvasZoom, 0.1)

        var guideX: CGFloat? = nil
        var guideY: CGFloat? = nil

        if isMagneticGridEnabled {
            let pitch = Self.magneticGridPitchPt
            let centerTableX = Self.referenceTableWidth * 0.5
            let centerTableY = Self.referenceTableHeight * 0.5

            // Peer & centerline alignment guides take priority within 7pt, otherwise snap to 24pt editorial grid
            var matchedPeerX = false
            if abs(targetTableX - centerTableX) < 8.0 {
                targetTableX = centerTableX
                guideX = centerTableX
                matchedPeerX = true
            } else {
                for peer in layers where peer.id != layerId {
                    let px = CGFloat(peer.x) * Self.referenceTableWidth
                    if abs(targetTableX - px) < 7.0 {
                        targetTableX = px
                        guideX = px
                        matchedPeerX = true
                        break
                    }
                }
            }
            if !matchedPeerX {
                targetTableX = (targetTableX / pitch).rounded() * pitch
            }

            var matchedPeerY = false
            if abs(targetTableY - centerTableY) < 8.0 {
                targetTableY = centerTableY
                guideY = centerTableY
                matchedPeerY = true
            } else {
                for peer in layers where peer.id != layerId {
                    let py = CGFloat(peer.y) * Self.referenceTableHeight
                    if abs(targetTableY - py) < 7.0 {
                        targetTableY = py
                        guideY = py
                        matchedPeerY = true
                        break
                    }
                }
            }
            if !matchedPeerY {
                targetTableY = (targetTableY / pitch).rounded() * pitch
            }
        }

        if (guideX != nil && activeSnapGuideX != guideX) || (guideY != nil && activeSnapGuideY != guideY) {
            AtelierHaptics.drawerTransition()
        }
        activeSnapGuideX = guideX
        activeSnapGuideY = guideY

        layers[idx].x = Float(targetTableX / Self.referenceTableWidth)
        layers[idx].y = Float(targetTableY / Self.referenceTableHeight)
    }

    private func updateLayer(id: UUID, mutate: (inout EditableSpatialLayer) -> Void) {
        guard let idx = layers.firstIndex(where: { $0.id == id }) else { return }
        mutate(&layers[idx])
    }

    private func shiftLayerZ(id: UUID, delta: Int) {
        var sorted = orderedLayers
        guard let pos = sorted.firstIndex(where: { $0.id == id }) else { return }
        let targetPos = min(max(pos + delta, 0), sorted.count - 1)
        guard targetPos != pos else { return }
        sorted.swapAt(pos, targetPos)
        for (i, entry) in sorted.enumerated() {
            if let rawIdx = layers.firstIndex(where: { $0.id == entry.id }) {
                layers[rawIdx].zIndex = Int32(i)
            }
        }
        AtelierHaptics.drawerTransition()
    }

    private func moveLayerToExtremeZ(id: UUID, toFront: Bool) {
        var sorted = orderedLayers
        guard let pos = sorted.firstIndex(where: { $0.id == id }) else { return }
        let moved = sorted.remove(at: pos)
        if toFront {
            sorted.append(moved)
        } else {
            sorted.insert(moved, at: 0)
        }
        for (i, entry) in sorted.enumerated() {
            if let rawIdx = layers.firstIndex(where: { $0.id == entry.id }) {
                layers[rawIdx].zIndex = Int32(i)
            }
        }
        AtelierHaptics.drawerTransition()
    }

    private func removeLayer(id: UUID) {
        layers.removeAll { $0.id == id }
        if selectedLayerId == id {
            selectedLayerId = layers.last?.id
        }
        AtelierHaptics.drawerTransition()
    }

    private func autoArrangeEditorialFlatLay(announceHaptic: Bool = true) {
        guard !layers.isEmpty else { return }
        let categorySlots: [(GarmentCategory, CGPoint, Float)] = [
            (.outerwear, CGPoint(x: 0.25, y: 0.30), -3.0),
            (.tailoring, CGPoint(x: 0.30, y: 0.32), -2.0),
            (.shirts, CGPoint(x: 0.50, y: 0.26), 1.5),
            (.knitwear, CGPoint(x: 0.54, y: 0.34), -1.5),
            (.trousers, CGPoint(x: 0.46, y: 0.68), 1.0),
            (.footwear, CGPoint(x: 0.74, y: 0.73), 4.0),
            (.accessories, CGPoint(x: 0.74, y: 0.28), -4.0),
            (.other, CGPoint(x: 0.26, y: 0.72), 2.0)
        ]

        var bucketCounts: [GarmentCategory: Int] = [:]
        withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
            for idx in layers.indices {
                let cat = store.items.first(where: { $0.id == layers[idx].itemId })?.category ?? .other
                let seen = bucketCounts[cat, default: 0]
                bucketCounts[cat] = seen + 1

                let slot = categorySlots.first(where: { $0.0 == cat }) ?? (.other, CGPoint(x: 0.5, y: 0.5), 0.0)
                let jitterX = Float(seen) * 0.06
                let jitterY = Float(seen) * 0.05
                layers[idx].x = Float(slot.1.x) + jitterX
                layers[idx].y = Float(slot.1.y) + jitterY
                layers[idx].rotationDeg = slot.2 + Float(seen) * 2.0
                layers[idx].scale = 1.0
                layers[idx].zIndex = Int32(idx)
            }
            canvasZoom = 1.0
            gestureBaseZoom = 1.0
            canvasPan = .zero
            gestureBasePan = .zero
        }
        if announceHaptic {
            AtelierHaptics.careTaskCompleted()
        }
    }

    private func saveEnsembleToVault(asNewCopy: Bool) {
        guard !layers.isEmpty else { return }
        let nowMs = AtelierStore.currentTimestampMs()
        let trimmed = outfitNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "Savile Ensemble #\(store.outfits.count + 1)" : trimmed

        let targetId: String
        let createdMs: Int64
        if !asNewCopy, let existingId = activeOutfitId,
           let existing = store.outfits.first(where: { $0.id == existingId }) {
            targetId = existing.id
            createdMs = existing.createdAtMs
        } else {
            targetId = "outfit-\(nowMs)-\(UUID().uuidString.prefix(4).lowercased())"
            createdMs = nowMs
        }

        let coreLayers: [SpatialCanvasLayer] = orderedLayers.enumerated().map { idx, layer in
            layer.toCoreLayer(normalizedZ: Int32(idx))
        }

        let outfit = SpatialOutfit(
            id: targetId,
            name: resolvedName,
            layers: coreLayers,
            createdAtMs: createdMs,
            updatedAtMs: nowMs
        )
        store.saveOutfit(outfit)
        activeOutfitId = targetId
        outfitNameDraft = resolvedName
        AtelierHaptics.careTaskCompleted()
    }

    private func loadSavedOutfitOntoTable(_ outfit: SpatialOutfit, announceToast: Bool = true) {
        activeOutfitId = outfit.id
        outfitNameDraft = outfit.name
        relitImageOverrides.removeAll()
        lastRelightSummary = nil

        let sorted = outfit.layers.sorted { $0.zIndex < $1.zIndex }
        layers = sorted.enumerated().map { idx, core in
            EditableSpatialLayer(
                itemId: core.itemId,
                zIndex: Int32(idx),
                x: core.x,
                y: core.y,
                scale: core.scale <= 0 ? 1.0 : core.scale,
                rotationDeg: core.rotationDeg,
                relitAssetHash: core.relitAssetHash
            )
        }
        selectedLayerId = layers.last?.id
        if announceToast {
            AtelierHaptics.drawerTransition()
            store.presentToast("Loaded \"\(outfit.name)\" onto cutting table")
        }
    }

    private func logWearForCurrentTable() {
        if let savedId = activeOutfitId,
           let saved = store.outfits.first(where: { $0.id == savedId }),
           Set(saved.layers.map(\.itemId)) == Set(layers.map(\.itemId)) {
            store.logSavedOutfitWear(outfitId: savedId)
        } else {
            let label = outfitNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.logStudioSelectionWear(
                itemIds: layers.map(\.itemId),
                label: label.isEmpty ? "cutting-table ensemble" : "\"\(label)\""
            )
        }
    }

    // MARK: - Neural / CoreImage Studio Light Harmonization (`SemanticIntelligenceEngine`)

    private func performStudioLightHarmonization() async {
        guard !layers.isEmpty else { return }
        isHarmonizingLight = true
        defer { isHarmonizingLight = false }

        var layerURLs: [String: URL] = [:]
        for layer in layers {
            guard layerURLs[layer.itemId] == nil,
                  let item = store.items.first(where: { $0.id == layer.itemId }),
                  let asset = item.primaryMediaAsset,
                  let resolvedURL = resolveLayerMediaURL(for: asset) else {
                continue
            }
            layerURLs[layer.itemId] = resolvedURL
        }

        if layerURLs.isEmpty {
            // Even when all pieces on the table are procedural material swatches without photos,
            // apply ambient Kelvin light harmonization immediately!
            AtelierHaptics.careTaskCompleted()
            lastRelightSummary = "Studio key light set to \(selectedKelvinPreset.displayLabel) (swatch mode)"
            return
        }

        do {
            let result = try await SemanticIntelligenceEngine.harmonizeStudioLighting(
                layerImageURLs: layerURLs,
                targetKelvin: selectedKelvinPreset.kelvin
            )

            var ingestedCount = 0
            for (itemId, relitURL) in result.relitLayerImages {
                if let nsImg = NSImage(contentsOf: relitURL) {
                    relitImageOverrides[itemId] = nsImg
                }
                let persistedHash = (try? store.ingestMedia(from: relitURL, role: .cutout))?.blake3Hash
                for idx in layers.indices where layers[idx].itemId == itemId {
                    if let hash = persistedHash {
                        layers[idx].relitAssetHash = hash
                    }
                    layers[idx].transientRelitURL = relitURL
                }
                ingestedCount += 1
            }

            AtelierHaptics.careTaskCompleted()
            lastRelightSummary = "Harmonized \(ingestedCount) layer\(ingestedCount == 1 ? "" : "s") to \(result.colorTemperatureKelvin)K in \(result.processingDurationMs) ms"
        } catch {
            store.presentToast("Studio light harmonization failed: \(error.localizedDescription)")
        }
    }

    private func resolveLayerMediaURL(for asset: MediaAsset) -> URL? {
        let preferredHash = asset.cutoutHash ?? asset.blake3Hash
        if let engine = store.engine,
           let path = try? engine.resolveBlobPath(blake3Hash: preferredHash, preferredWidthPx: 1280),
           FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let cutoutPath = asset.cutoutPath, !cutoutPath.isEmpty {
            let full = cutoutPath.hasPrefix("/") ? cutoutPath : store.vaultRootURL.appendingPathComponent(cutoutPath).path
            if FileManager.default.fileExists(atPath: full) {
                return URL(fileURLWithPath: full)
            }
        }
        if !asset.originalPath.isEmpty {
            let full = asset.originalPath.hasPrefix("/") ? asset.originalPath : store.vaultRootURL.appendingPathComponent(asset.originalPath).path
            if FileManager.default.fileExists(atPath: full) {
                return URL(fileURLWithPath: full)
            }
        }
        return nil
    }
}

// MARK: - Woven Savile Row Linen Cutting-Table Canvas & Architectural Rulers

private struct SavileRowLinenCuttingTableBackdrop: View {
    let zoom: CGFloat
    let tableOrigin: CGPoint
    let referenceSize: CGSize
    let showMagneticGrid: Bool
    let gridPitch: CGFloat
    let snapGuideX: CGFloat?
    let snapGuideY: CGFloat?

    @Environment(\.atelierPalette) private var palette

    var body: some View {
        let linenBase = palette.isDark
            ? OklchColorEngine.displayP3Color(l: 0.175, c: 0.014, hDegrees: 62)
            : OklchColorEngine.displayP3Color(l: 0.952, c: 0.015, hDegrees: 83)
        let weaveLine = palette.inkPrimary.opacity(palette.isDark ? 0.045 : 0.035)
        let brassTick = OklchColorEngine.displayP3Color(l: palette.isDark ? 0.75 : 0.54, c: 0.125, hDegrees: 70)

        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(linenBase))

            // Fine woven Savile Row cutting-cloth cross-hatch
            let weaveSpacing: CGFloat = 14
            var weavePath = Path()
            var wx: CGFloat = 0
            while wx <= size.width {
                weavePath.move(to: CGPoint(x: wx, y: 0))
                weavePath.addLine(to: CGPoint(x: wx, y: size.height))
                wx += weaveSpacing
            }
            var wy: CGFloat = 0
            while wy <= size.height {
                weavePath.move(to: CGPoint(x: 0, y: wy))
                weavePath.addLine(to: CGPoint(x: size.width, y: wy))
                wy += weaveSpacing
            }
            context.stroke(weavePath, with: .color(weaveLine), lineWidth: 0.5)

            // Central Cutting-Table Focal Platen Frame
            let focalRect = CGRect(
                x: tableOrigin.x,
                y: tableOrigin.y,
                width: referenceSize.width * zoom,
                height: referenceSize.height * zoom
            )
            context.stroke(
                Path(roundedRect: focalRect, cornerRadius: 12 * zoom),
                with: .color(brassTick.opacity(0.28)),
                style: StrokeStyle(lineWidth: 1.0, dash: [6, 5])
            )

            // Optional 24pt Magnetic Editorial Grid Crosshairs
            if showMagneticGrid {
                let scaledPitch = max(gridPitch * zoom, 10)
                var gridPath = Path()
                let startX = tableOrigin.x.truncatingRemainder(dividingBy: scaledPitch)
                let startY = tableOrigin.y.truncatingRemainder(dividingBy: scaledPitch)

                var gx = startX
                while gx <= size.width {
                    var gy = startY
                    while gy <= size.height {
                        gridPath.move(to: CGPoint(x: gx - 2.2, y: gy))
                        gridPath.addLine(to: CGPoint(x: gx + 2.2, y: gy))
                        gridPath.move(to: CGPoint(x: gx, y: gy - 2.2))
                        gridPath.addLine(to: CGPoint(x: gx, y: gy + 2.2))
                        gy += scaledPitch
                    }
                    gx += scaledPitch
                }
                context.stroke(gridPath, with: .color(brassTick.opacity(0.26)), lineWidth: 0.75)
            }

            // Active Magnetic Snap Alignment Guide Hairlines
            if let sx = snapGuideX {
                let screenX = tableOrigin.x + sx * zoom
                var vGuide = Path()
                vGuide.move(to: CGPoint(x: screenX, y: 0))
                vGuide.addLine(to: CGPoint(x: screenX, y: size.height))
                context.stroke(vGuide, with: .color(brassTick.opacity(0.88)), style: StrokeStyle(lineWidth: 1.15, dash: [5, 3]))
            }
            if let sy = snapGuideY {
                let screenY = tableOrigin.y + sy * zoom
                var hGuide = Path()
                hGuide.move(to: CGPoint(x: 0, y: screenY))
                hGuide.addLine(to: CGPoint(x: size.width, y: screenY))
                context.stroke(hGuide, with: .color(brassTick.opacity(0.88)), style: StrokeStyle(lineWidth: 1.15, dash: [5, 3]))
            }

            // Top & Left Architectural Brass Ruler Ticks
            let rulerBand: CGFloat = 22
            let rulerBg = palette.surfaceElevated.opacity(0.86)
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: rulerBand)), with: .color(rulerBg))
            context.fill(Path(CGRect(x: 0, y: rulerBand, width: rulerBand, height: size.height - rulerBand)), with: .color(rulerBg))

            let tickStep = max(24.0 * zoom, 12.0)
            var rulerTicks = Path()
            var rx = tableOrigin.x.truncatingRemainder(dividingBy: tickStep)
            if rx < 0 { rx += tickStep }
            var tickCounter = 0
            while rx <= size.width {
                let isMajor = (tickCounter % 4 == 0)
                let h: CGFloat = isMajor ? 10 : 5
                rulerTicks.move(to: CGPoint(x: rx, y: rulerBand - h))
                rulerTicks.addLine(to: CGPoint(x: rx, y: rulerBand))
                rx += tickStep
                tickCounter += 1
            }

            var ry = tableOrigin.y.truncatingRemainder(dividingBy: tickStep)
            if ry < 0 { ry += tickStep }
            tickCounter = 0
            while ry <= size.height {
                if ry > rulerBand {
                    let isMajor = (tickCounter % 4 == 0)
                    let w: CGFloat = isMajor ? 10 : 5
                    rulerTicks.move(to: CGPoint(x: rulerBand - w, y: ry))
                    rulerTicks.addLine(to: CGPoint(x: rulerBand, y: ry))
                }
                ry += tickStep
                tickCounter += 1
            }
            rulerTicks.move(to: CGPoint(x: 0, y: rulerBand))
            rulerTicks.addLine(to: CGPoint(x: size.width, y: rulerBand))
            rulerTicks.move(to: CGPoint(x: rulerBand, y: 0))
            rulerTicks.addLine(to: CGPoint(x: rulerBand, y: size.height))
            context.stroke(rulerTicks, with: .color(palette.inkTertiary.opacity(0.48)), lineWidth: 0.8)
        }
    }
}

// MARK: - Interactive 2.5D Garment Cutout Layer Node

private struct SpatialCuttingTableLayerNode: View {
    let store: AtelierStore
    let item: ItemRecord
    let layer: EditableSpatialLayer
    let elevationRank: Int
    let canvasZoom: CGFloat
    let isSelected: Bool
    let relitOverrideImage: NSImage?
    let onSelect: () -> Void
    let onDragTableDelta: (Float, Float, CGSize) -> Void
    let onDragEnded: () -> Void
    let onScaleChanged: (Float) -> Void
    let onRotationChanged: (Float) -> Void
    let onBringForward: () -> Void
    let onSendBackward: () -> Void
    let onBringToFront: () -> Void
    let onSendToBack: () -> Void
    let onRemove: () -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var cutoutImage: NSImage? = nil
    @State private var dragAnchorNorm: (Float, Float)? = nil
    @State private var scaleAnchor: Float? = nil
    @State private var rotationAnchorDeg: Float? = nil

    private var baseDimensionPt: CGFloat {
        switch item.category {
        case .outerwear, .tailoring: return 225
        case .trousers: return 230
        case .shirts, .knitwear: return 195
        case .footwear: return 155
        case .accessories, .other: return 130
        }
    }

    var body: some View {
        let effectiveScale = CGFloat(max(layer.scale, 0.25)) * canvasZoom
        let shadowRadius = (5.0 + CGFloat(min(elevationRank, 8)) * 3.8) * canvasZoom
        let shadowOffsetX = (3.0 + CGFloat(min(elevationRank, 8)) * 1.9) * canvasZoom
        let shadowOffsetY = (5.0 + CGFloat(min(elevationRank, 8)) * 2.8) * canvasZoom
        let displayImage = relitOverrideImage ?? cutoutImage

        ZStack {
            if let nsImg = displayImage {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: baseDimensionPt, height: baseDimensionPt)
            } else {
                swatchCutoutFallbackPlaque
                    .frame(width: baseDimensionPt * 0.82, height: baseDimensionPt * 0.72)
            }
        }
        .shadow(
            color: Color.black.opacity(palette.isDark ? 0.46 : 0.24),
            radius: shadowRadius,
            x: shadowOffsetX,
            y: shadowOffsetY
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        palette.accentLeather,
                        style: StrokeStyle(lineWidth: 1.5 / max(effectiveScale, 0.35), dash: [5, 3])
                    )
                    .padding(-6)
            }
        }
        .rotationEffect(.degrees(Double(layer.rotationDeg)))
        .scaleEffect(effectiveScale)
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragAnchorNorm == nil {
                        onSelect()
                        dragAnchorNorm = (layer.x, layer.y)
                    }
                    if let anchor = dragAnchorNorm {
                        onDragTableDelta(anchor.0, anchor.1, value.translation)
                    }
                }
                .onEnded { _ in
                    dragAnchorNorm = nil
                    onDragEnded()
                }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { factor in
                    if scaleAnchor == nil {
                        onSelect()
                        scaleAnchor = layer.scale
                    }
                    if let base = scaleAnchor {
                        onScaleChanged(base * Float(factor))
                    }
                }
                .onEnded { _ in
                    scaleAnchor = nil
                }
        )
        .simultaneousGesture(
            RotationGesture()
                .onChanged { angle in
                    if rotationAnchorDeg == nil {
                        onSelect()
                        rotationAnchorDeg = layer.rotationDeg
                    }
                    if let base = rotationAnchorDeg {
                        onRotationChanged(base + Float(angle.degrees))
                    }
                }
                .onEnded { _ in
                    rotationAnchorDeg = nil
                }
        )
        .contextMenu {
            Button("Bring to Front", action: onBringToFront)
            Button("Bring Forward", action: onBringForward)
            Button("Send Backward", action: onSendBackward)
            Button("Send to Back", action: onSendToBack)
            Divider()
            Button("Reset Scale & Rotation") {
                onScaleChanged(1.0)
                onRotationChanged(0.0)
            }
            Button("Inspect Garment Details") {
                store.openInspectionDrawer(for: item.id)
            }
            Divider()
            Button("Remove from Cutting Table", role: .destructive, action: onRemove)
        }
        .task(id: "\(item.id)-\(layer.relitAssetHash ?? "base")-\(item.primaryMediaAsset?.cutoutHash ?? "raw")") {
            if let relitHash = layer.relitAssetHash,
               let engine = store.engine,
               let relitPath = try? engine.resolveBlobPath(blake3Hash: relitHash, preferredWidthPx: 960),
               let decodedRelit = await AtelierMipmapImageCache.shared.decodeImageOffMainThread(
                   filePath: relitPath,
                   cacheKey: "relit-\(relitHash)@960",
                   maxPixelSize: 960
               ) {
                cutoutImage = decodedRelit
                return
            }
            if let asset = item.primaryMediaAsset {
                cutoutImage = await store.loadThumbnail(for: asset, preferredWidthPx: 960)
            } else {
                cutoutImage = nil
            }
        }
    }

    private var swatchCutoutFallbackPlaque: some View {
        let swatchColor = OklchColorEngine.color(from: item.material.oklchPrimary)
        let isLight = item.material.oklchPrimary.l > 0.72

        return VStack(spacing: 8) {
            Image(systemName: item.category.sfSymbol)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(isLight ? Color.black.opacity(0.82) : Color.white)

            Text(item.name)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(isLight ? Color.black.opacity(0.86) : Color.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 8)

            Text(item.brand.uppercased())
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(isLight ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(swatchColor)
                .atelierMaterialSwatch(
                    fabricType: item.material.fabricType,
                    sheen: item.material.sheen,
                    roughness: item.material.roughness
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.65), lineWidth: 1.4)
        )
    }
}

// MARK: - Closet Cutout Rail Row

private struct ClosetRailGarmentRow: View {
    let store: AtelierStore
    let item: ItemRecord
    let countOnTable: Int
    let onDropToTable: () -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var thumb: NSImage? = nil

    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                if let img = thumb {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                        .overlay {
                            Image(systemName: item.category.sfSymbol)
                                .font(.system(size: 13))
                                .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                        }
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(item.brand)
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                    if item.status == .inTransit {
                        Text("IN TRANSIT")
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.accentLeather)
                    }
                }
            }

            Spacer(minLength: 2)

            Button(action: onDropToTable) {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                    if countOnTable > 0 {
                        Text("\(countOnTable)")
                            .font(AtelierTypography.monoSmall)
                    }
                }
                .foregroundStyle(countOnTable > 0 ? Color.white : palette.inkPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(countOnTable > 0 ? palette.accentLeather : palette.surfaceElevated)
                )
                .overlay(
                    Capsule().strokeBorder(palette.borderStrong, lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .help("Drop onto cutting table")
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))
        .draggable(item.id)
        .task(id: item.primaryMediaAsset?.blake3Hash ?? "none") {
            if let asset = item.primaryMediaAsset {
                thumb = await store.loadThumbnail(for: asset, preferredWidthPx: 160)
            }
        }
    }
}

// MARK: - Machined Brass Rotation Dial Knob

private struct BrassRotationDialKnob: View {
    @Binding var angleDeg: Double

    var body: some View {
        let gold = Color(.displayP3, red: 0.94, green: 0.83, blue: 0.55)
        let bronze = Color(.displayP3, red: 0.56, green: 0.39, blue: 0.14)

        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [gold, bronze], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(gold.opacity(0.8), lineWidth: 0.9))

                Capsule()
                    .fill(Color(.displayP3, red: 0.22, green: 0.14, blue: 0.04))
                    .frame(width: 2.2, height: geo.size.height * 0.36)
                    .offset(y: -geo.size.height * 0.18)
                    .rotationEffect(.degrees(angleDeg))
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.location.x - center.x
                        let dy = value.location.y - center.y
                        let rad = atan2(dx, -dy)
                        angleDeg = rad * 180.0 / .pi
                    }
            )
        }
    }
}

// MARK: - Miniature Editorial Flat-Lay Card (Saved Ensemble Preview + 1-Click "Log Outfit Wear")

private struct MiniatureEditorialFlatLayCard: View {
    let store: AtelierStore
    let outfit: SpatialOutfit
    let isActiveOnTable: Bool
    let onLoadToTable: () -> Void
    let onLogOutfitWear: () -> Void
    let onDeleteOutfit: () -> Void

    @Environment(\.atelierPalette) private var palette

    private var sortedLayers: [SpatialCanvasLayer] {
        outfit.layers.sorted { $0.zIndex < $1.zIndex }
    }

    var body: some View {
        let uniquePieceCount = Set(outfit.layers.map(\.itemId)).count

        VStack(alignment: .leading, spacing: 8) {
            // Proportional 2.5D Miniature Flat-Lay Platen
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(palette.surfaceElevated)

                GeometryReader { geo in
                    ForEach(Array(sortedLayers.enumerated()), id: \.offset) { idx, layer in
                        if let item = store.items.first(where: { $0.id == layer.itemId }) {
                            MiniatureFlatLayLayerThumb(store: store, item: item)
                                .frame(width: 36 * CGFloat(max(min(layer.scale, 1.5), 0.5)), height: 36 * CGFloat(max(min(layer.scale, 1.5), 0.5)))
                                .rotationEffect(.degrees(Double(layer.rotationDeg)))
                                .shadow(color: Color.black.opacity(0.18), radius: CGFloat(2 + idx), x: 1, y: 2)
                                .position(
                                    x: min(max(CGFloat(layer.x), 0.14), 0.86) * geo.size.width,
                                    y: min(max(CGFloat(layer.y), 0.18), 0.82) * geo.size.height
                                )
                        }
                    }
                }
            }
            .frame(width: 224, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 0.8)
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: onLoadToTable)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(outfit.name)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                    Text("\(uniquePieceCount) piece\(uniquePieceCount == 1 ? "" : "s") · \(outfit.layers.count) layers")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkTertiary)
                }

                Spacer()

                Button(action: onDeleteOutfit) {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.dangerCrimson.opacity(0.8))
                }
                .buttonStyle(.plain)
            }
            .frame(width: 224)

            HStack(spacing: 6) {
                Button(action: onLoadToTable) {
                    Text(isActiveOnTable ? "Active" : "Open Table")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(isActiveOnTable ? palette.accentLeather : palette.accentNavy)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.borderHairline, lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Button(action: onLogOutfitWear) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .bold))
                        Text("Log Outfit Wear")
                            .font(AtelierTypography.microBadge)
                    }
                    .foregroundStyle(palette.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(palette.inkPrimary))
                }
                .buttonStyle(.plain)
            }
            .frame(width: 224)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isActiveOnTable ? palette.accentLeather.opacity(0.10) : palette.surfaceInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isActiveOnTable ? palette.accentLeather : palette.borderHairline, lineWidth: isActiveOnTable ? 1.35 : 1.0)
        )
    }
}

private struct MiniatureFlatLayLayerThumb: View {
    let store: AtelierStore
    let item: ItemRecord

    @State private var thumb: NSImage? = nil

    var body: some View {
        Group {
            if let img = thumb {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                    .overlay {
                        Image(systemName: item.category.sfSymbol)
                            .font(.system(size: 13))
                            .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.75), lineWidth: 0.9)
                    )
            }
        }
        .task(id: item.primaryMediaAsset?.blake3Hash ?? "none") {
            if let asset = item.primaryMediaAsset {
                thumb = await store.loadThumbnail(for: asset, preferredWidthPx: 160)
            }
        }
    }
}
