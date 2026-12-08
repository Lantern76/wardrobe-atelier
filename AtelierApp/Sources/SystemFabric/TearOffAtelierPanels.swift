import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Always-On-Top AppKit Floating Utility Panel (`NSPanel`)

private final class AtelierFloatingNSPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Manages detached, always-on-top macOS `NSPanel` floating windows (`.floating` window level,
/// `hidesOnDeactivate = false`, `NSVisualEffectView` vibrancy) so tailors' sizing cards and the
/// 2.5×–4× Optical Weave & Stitching Loupe remain visible right beside Safari while shopping online.
@MainActor
public final class TearOffPanelController: NSObject, ObservableObject, NSWindowDelegate {
    public static let shared = TearOffPanelController()

    @Published public private(set) var isSizingCardVisible: Bool = false
    @Published public private(set) var isOpticalLoupeVisible: Bool = false
    @Published public var loupeTargetItemId: String? = nil

    private var sizingPanel: AtelierFloatingNSPanel?
    private var loupePanel: AtelierFloatingNSPanel?
    private var keyDownMonitor: Any?
    private weak var monitoredStore: AtelierStore?

    override private init() {
        super.init()
    }

    // MARK: - 1. Tear-Off Tailor's Sizing Quick-Card (`⌘⇧S`)

    public func toggleSizingQuickCard(store: AtelierStore) {
        if isSizingCardVisible, let panel = sizingPanel, panel.isVisible {
            closeSizingQuickCard()
        } else {
            showSizingQuickCard(store: store)
        }
    }

    public func showSizingQuickCard(store: AtelierStore) {
        let panel: AtelierFloatingNSPanel
        if let existing = sizingPanel {
            panel = existing
        } else {
            let rect = NSRect(x: 120, y: 160, width: 396, height: 540)
            let created = makeFloatingVibrancyPanel(
                contentRect: rect,
                title: "Tailor's Sizing Quick-Card",
                minSize: NSSize(width: 356, height: 420)
            )
            created.setFrameAutosaveName("com.wardrobeatelier.tearoff.sizingQuickCard")
            self.sizingPanel = created
            panel = created
        }

        let rootView = TearOffSizingQuickCardView(
            store: store,
            onClose: { [weak self] in
                self?.closeSizingQuickCard()
            }
        )
        installSwiftUIContent(rootView, into: panel, appearanceMode: store.appearanceMode)
        positionNearActiveScreenEdgeIfFirstShow(panel, defaultWidth: 396, defaultHeight: 540, xOffsetFromRight: 430)

        panel.orderFrontRegardless()
        isSizingCardVisible = true
        AtelierHaptics.drawerTransition()
    }

    public func closeSizingQuickCard() {
        sizingPanel?.orderOut(nil)
        isSizingCardVisible = false
    }

    // MARK: - 2. Optical Weave & Stitching Loupe (`Space`bar)

    public func toggleOpticalLoupe(store: AtelierStore, for item: ItemRecord? = nil) {
        let resolvedItem = item ?? store.inspectedItem
        if isOpticalLoupeVisible, let panel = loupePanel, panel.isVisible {
            if let explicit = item, explicit.id != loupeTargetItemId {
                showOpticalLoupe(store: store, for: explicit)
            } else {
                closeOpticalLoupe()
            }
        } else if let target = resolvedItem {
            showOpticalLoupe(store: store, for: target)
        } else {
            store.presentToast("Inspect a garment first, then press Space for the Optical Weave Loupe")
        }
    }

    public func showOpticalLoupe(store: AtelierStore, for item: ItemRecord) {
        loupeTargetItemId = item.id

        let panel: AtelierFloatingNSPanel
        if let existing = loupePanel {
            panel = existing
        } else {
            let rect = NSRect(x: 180, y: 180, width: 416, height: 548)
            let created = makeFloatingVibrancyPanel(
                contentRect: rect,
                title: "Optical Weave & Stitching Loupe",
                minSize: NSSize(width: 380, height: 490)
            )
            created.setFrameAutosaveName("com.wardrobeatelier.tearoff.opticalLoupe")
            self.loupePanel = created
            panel = created
        }

        let rootView = OpticalWeaveLoupePanelView(
            store: store,
            controller: self,
            onClose: { [weak self] in
                self?.closeOpticalLoupe()
            }
        )
        installSwiftUIContent(rootView, into: panel, appearanceMode: store.appearanceMode)
        positionNearActiveScreenEdgeIfFirstShow(panel, defaultWidth: 416, defaultHeight: 548, xOffsetFromRight: 860)

        panel.orderFrontRegardless()
        isOpticalLoupeVisible = true
        AtelierHaptics.drawerTransition()
    }

    public func closeOpticalLoupe() {
        loupePanel?.orderOut(nil)
        isOpticalLoupeVisible = false
    }

    /// Synchronizes the Optical Loupe's active garment whenever the user clicks a different piece while the loupe is open.
    public func syncInspectedItemIfVisible(store: AtelierStore) {
        guard isOpticalLoupeVisible, let inspected = store.inspectedItem else { return }
        if loupeTargetItemId != inspected.id {
            loupeTargetItemId = inspected.id
        }
    }

    // MARK: - Safe `Space`bar & `Esc` Event Monitor (Preserves Normal Space Typing in TextFields)

    public func installKeyboardMonitor(store: AtelierStore) {
        self.monitoredStore = store
        guard keyDownMonitor == nil else { return }

        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let store = self.monitoredStore else { return event }

            // Never intercept keystrokes when the user is typing inside an NSText / NSTextView field
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSText {
                return event
            }

            let disallowedModifiers: NSEvent.ModifierFlags = [.command, .option, .control]
            let hasModifiers = !event.modifierFlags.intersection(disallowedModifiers).isEmpty

            // Spacebar (keyCode 49): toggle 2.5x-4x Optical Weave Loupe when inspecting a garment
            if event.keyCode == 49 && !hasModifiers {
                guard store.activeEditorMode == nil && !store.isVaultSheetPresented else {
                    return event
                }
                if self.isOpticalLoupeVisible {
                    self.closeOpticalLoupe()
                    return nil
                } else if let inspected = store.inspectedItem {
                    self.showOpticalLoupe(store: store, for: inspected)
                    return nil
                }
            }

            // Escape (keyCode 53): dismiss Optical Loupe first if currently open
            if event.keyCode == 53 && !hasModifiers && self.isOpticalLoupeVisible {
                self.closeOpticalLoupe()
                return nil
            }

            return event
        }
    }

    // MARK: - NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if closingWindow === sizingPanel {
            isSizingCardVisible = false
        } else if closingWindow === loupePanel {
            isOpticalLoupeVisible = false
        }
    }

    // MARK: - Private NSPanel Construction Helpers

    private func makeFloatingVibrancyPanel(
        contentRect: NSRect,
        title: String,
        minSize: NSSize
    ) -> AtelierFloatingNSPanel {
        let style: NSWindow.StyleMask = [
            .titled,
            .closable,
            .resizable,
            .utilityWindow,
            .nonactivatingPanel,
            .fullSizeContentView
        ]
        let panel = AtelierFloatingNSPanel(
            contentRect: contentRect,
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.minSize = minSize
        panel.delegate = self
        return panel
    }

    private func installSwiftUIContent<Content: View>(
        _ content: Content,
        into panel: AtelierFloatingNSPanel,
        appearanceMode: AtelierAppearanceMode
    ) {
        let effectView = NSVisualEffectView(frame: panel.contentView?.bounds ?? .zero)
        effectView.autoresizingMask = [.width, .height]
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active

        let styledContent = content
            .preferredColorScheme(appearanceMode.preferredColorScheme)

        let hostingView = NSHostingView(rootView: styledContent)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(hostingView)

        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: effectView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor)
        ])

        panel.contentView = effectView
    }

    private func positionNearActiveScreenEdgeIfFirstShow(
        _ panel: AtelierFloatingNSPanel,
        defaultWidth: CGFloat,
        defaultHeight: CGFloat,
        xOffsetFromRight: CGFloat
    ) {
        guard !panel.isVisible else { return }
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let targetX = max(visible.minX + 24, visible.maxX - xOffsetFromRight)
            let targetY = max(visible.minY + 48, visible.midY - defaultHeight * 0.5)
            panel.setFrame(
                NSRect(x: targetX, y: targetY, width: defaultWidth, height: defaultHeight),
                display: true
            )
        }
    }
}

// MARK: - 1. Tear-Off Tailor's Sizing Quick-Card SwiftUI Content

private enum QuickCardMeasurementUnit: String, CaseIterable, Identifiable {
    case millimeters = "mm"
    case inches = "in"

    var id: String { rawValue }
}

private struct TearOffSizingQuickCardView: View {
    @ObservedObject var store: AtelierStore
    let onClose: () -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var unit: QuickCardMeasurementUnit = .inches
    @State private var benchmarkLastId: String = ""
    @State private var benchmarkSizeLabel: String = "UK 8.5 E"
    @State private var targetLastId: String = ""

    private var palette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    private var ownedFootwear: [ItemRecord] {
        store.items.filter { $0.category == .footwear && !$0.sizeLabel.isEmpty }
    }

    var body: some View {
        let p = palette
        let lasts = store.listHeritageLasts()

        VStack(spacing: 0) {
            // Floating Header Bar (leaves left clearance for native NSPanel close traffic-light)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("TAILOR'S QUICK-CARD")
                            .font(AtelierTypography.sectionEyebrow)
                            .tracking(0.7)
                            .foregroundStyle(p.accentLeather)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(p.statusEmerald)
                                .frame(width: 5.5, height: 5.5)
                            Text("Pinned Above Safari")
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(p.statusEmerald)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(p.statusEmerald.opacity(0.14)))
                    }

                    Text("Owned Sizing & Heritage Shoe Lasts")
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(p.inkPrimary)
                }

                Spacer()

                // Unit Toggle (in / mm)
                HStack(spacing: 2) {
                    ForEach(QuickCardMeasurementUnit.allCases) { u in
                        let selected = unit == u
                        Button {
                            unit = u
                        } label: {
                            Text(u.rawValue)
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(selected ? p.canvas : p.inkSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(selected ? p.inkPrimary : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 7).fill(p.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(p.borderHairline, lineWidth: 1))
            }
            .padding(.top, 26)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider().overlay(p.borderHairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Section 1: Anatomical Sizing Profiles
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ANATOMICAL MEASUREMENTS (\(store.sizes.count))")
                            .font(AtelierTypography.sectionEyebrow)
                            .tracking(0.6)
                            .foregroundStyle(p.inkSecondary)

                        if store.sizes.isEmpty {
                            Text("No sizing profiles recorded yet. Add shirt, trouser, or foot measurements in Sizing & Lasts (⌘5).")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(p.inkSecondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).fill(p.surfaceInset))
                        } else {
                            ForEach(store.sizes, id: \.id) { profile in
                                sizingProfileCompactCard(profile, palette: p)
                            }
                        }
                    }

                    // Section 2: Owned Footwear Reference Sizes
                    if !ownedFootwear.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("OWNED BENCHMARK FOOTWEAR")
                                .font(AtelierTypography.sectionEyebrow)
                                .tracking(0.6)
                                .foregroundStyle(p.inkSecondary)

                            VStack(spacing: 6) {
                                ForEach(ownedFootwear.prefix(5), id: \.id) { shoe in
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(OklchColorEngine.color(from: shoe.material.oklchPrimary))
                                            .frame(width: 9, height: 9)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(shoe.name)
                                                .font(AtelierTypography.captionMedium)
                                                .foregroundStyle(p.inkPrimary)
                                                .lineLimit(1)
                                            Text(shoe.brand)
                                                .font(AtelierTypography.microBadge)
                                                .foregroundStyle(p.inkSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(shoe.sizeLabel)
                                            .font(AtelierTypography.ledgerNumber)
                                            .foregroundStyle(p.accentNavy)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(p.accentNavy.opacity(0.12)))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(p.surfaceInset))
                                }
                            }
                        }
                    }

                    // Section 3: Instant Heritage Last Cross-Maker Predictor
                    if lasts.count >= 2 {
                        heritageLastMiniPredictor(lasts: lasts, palette: p)
                    }
                }
                .padding(16)
            }
        }
        .background(p.surfaceElevated.opacity(p.isDark ? 0.86 : 0.92))
        .environment(\.atelierPalette, p)
        .onAppear {
            let lasts = store.listHeritageLasts()
            if benchmarkLastId.isEmpty, let first = lasts.first {
                benchmarkLastId = first.lastId
            }
            if targetLastId.isEmpty, let second = lasts.dropFirst().first ?? lasts.first {
                targetLastId = second.lastId
            }
            if let footProfile = store.sizes.first(where: { $0.category == .footwear }),
               !footProfile.value.isEmpty {
                benchmarkSizeLabel = footProfile.value
            } else if let firstShoe = ownedFootwear.first {
                benchmarkSizeLabel = firstShoe.sizeLabel
            }
        }
    }

    private func sizingProfileCompactCard(_ profile: SizingProfile, palette p: AtelierPalette) -> some View {
        let specs = formattedMeasurements(for: profile)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: profile.category.sfSymbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(p.accentLeather)
                    Text(profile.label)
                        .font(AtelierTypography.bodySemibold)
                        .foregroundStyle(p.inkPrimary)
                }
                Spacer()
                Text(profile.value)
                    .font(AtelierTypography.ledgerNumber)
                    .foregroundStyle(p.accentLeather)

                Button {
                    let summary = ([ "\(profile.label): \(profile.value)" ] + specs.map { "\($0.0) \($0.1)" }).joined(separator: " · ")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(summary, forType: .string)
                    AtelierHaptics.wearLogged()
                    store.presentToast("Copied \(profile.label) measurements")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.inkSecondary)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(p.surfaceElevated))
                }
                .buttonStyle(.plain)
                .help("Copy measurements to clipboard")
            }

            if !specs.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                    spacing: 5
                ) {
                    ForEach(specs, id: \.0) { key, val in
                        HStack {
                            Text(key)
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(p.inkSecondary)
                            Spacer()
                            Text(val)
                                .font(AtelierTypography.monoSmall)
                                .foregroundStyle(p.inkPrimary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(p.surfaceElevated.opacity(0.75)))
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.borderHairline, lineWidth: 1))
    }

    private func heritageLastMiniPredictor(lasts: [LastGeometrySpec], palette p: AtelierPalette) -> some View {
        let footProfile = store.sizes.first(where: { $0.category == .footwear })
        let prediction = store.predictHeritageLastFit(
            benchmarkLastId: benchmarkLastId,
            benchmarkSizeLabel: benchmarkSizeLabel,
            targetLastId: targetLastId,
            footLengthMm: footProfile?.footLengthMm,
            ballGirthMm: footProfile?.ballGirthMm
        )

        return VStack(alignment: .leading, spacing: 8) {
            Text("LIVE HERITAGE LAST CONVERTER")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(p.inkSecondary)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Benchmark:")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(p.inkSecondary)
                        .frame(width: 68, alignment: .leading)

                    Picker("", selection: $benchmarkLastId) {
                        ForEach(lasts, id: \.lastId) { spec in
                            Text("\(spec.maker) \(spec.lastName)").tag(spec.lastId)
                        }
                    }
                    .labelsHidden()
                }

                HStack(spacing: 6) {
                    Text("Your Size:")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(p.inkSecondary)
                        .frame(width: 68, alignment: .leading)

                    TextField("e.g. UK 8.5 E / US 9.5 D", text: $benchmarkSizeLabel)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(p.inkPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(p.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(p.borderHairline, lineWidth: 1))
                }

                HStack(spacing: 6) {
                    Text("Target Last:")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(p.inkSecondary)
                        .frame(width: 68, alignment: .leading)

                    Picker("", selection: $targetLastId) {
                        ForEach(lasts, id: \.lastId) { spec in
                            Text("\(spec.maker) \(spec.lastName)").tag(spec.lastId)
                        }
                    }
                    .labelsHidden()
                }

                if let pred = prediction {
                    Divider().overlay(p.borderHairline)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recommended Size")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(p.inkSecondary)
                            Text(pred.recommendedSizeLabel)
                                .font(AtelierTypography.serif(size: 18, weight: .bold))
                                .foregroundStyle(p.accentLeather)
                        }
                        Spacer()
                        Text(String(format: "%.0f%% confidence", pred.confidenceScore * 100))
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(p.statusEmerald)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(p.statusEmerald.opacity(0.14)))
                    }

                    if !pred.zones.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(pred.zones, id: \.zoneName) { zone in
                                Text("\(zone.zoneName): \(verdictShortLabel(zone.verdict))")
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(verdictColor(zone.verdict, palette: p))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(p.surfaceElevated))
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(p.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.borderHairline, lineWidth: 1))
        }
    }

    private func verdictShortLabel(_ verdict: FitZoneVerdict) -> String {
        switch verdict {
        case .tight: return "Snug"
        case .tailoredIdeal: return "Ideal"
        case .relaxedLoose: return "Roomy"
        }
    }

    private func verdictColor(_ verdict: FitZoneVerdict, palette p: AtelierPalette) -> Color {
        switch verdict {
        case .tight: return p.accentLeather
        case .tailoredIdeal: return p.statusEmerald
        case .relaxedLoose: return p.accentNavy
        }
    }

    private func formattedMeasurements(for profile: SizingProfile) -> [(String, String)] {
        let pairs: [(String, Float?)] = [
            ("Chest", profile.chestMm),
            ("Shoulder", profile.shoulderMm),
            ("Sleeve", profile.sleeveMm),
            ("Length", profile.lengthMm),
            ("Waist", profile.waistMm),
            ("Rise", profile.riseMm),
            ("Thigh", profile.thighMm),
            ("Inseam", profile.inseamMm),
            ("Hem", profile.hemMm),
            ("Foot", profile.footLengthMm),
            ("Ball Girth", profile.ballGirthMm),
            ("Instep", profile.instepGirthMm)
        ]
        return pairs.compactMap { label, rawMm in
            guard let mm = rawMm, mm > 0 else { return nil }
            switch unit {
            case .millimeters:
                return (label, String(format: "%.0f mm", mm))
            case .inches:
                return (label, String(format: "%.2f\"", mm / 25.4))
            }
        }
    }
}

// MARK: - 2. Optical Weave & Stitching Loupe (`2.5×` – `4.0×`) SwiftUI Content

private struct OpticalWeaveLoupePanelView: View {
    @ObservedObject var store: AtelierStore
    @ObservedObject var controller: TearOffPanelController
    let onClose: () -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var fullResImage: NSImage? = nil
    @State private var magnification: CGFloat = 3.0
    @State private var normalizedFocus: CGPoint = CGPoint(x: 0.5, y: 0.5)

    private var palette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    private var activeItem: ItemRecord? {
        if let targetId = controller.loupeTargetItemId,
           let hit = store.items.first(where: { $0.id == targetId }) {
            return hit
        }
        return store.inspectedItem
    }

    var body: some View {
        let p = palette

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("OPTICAL WEAVE & STITCHING LOUPE")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.7)
                        .foregroundStyle(p.accentLeather)

                    Text(activeItem?.name ?? "Select a Garment")
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(p.inkPrimary)
                        .lineLimit(1)
                }

                Spacer()

                Text(String(format: "%.1f×", magnification))
                    .font(AtelierTypography.mono(size: 13, weight: .bold))
                    .foregroundStyle(p.canvas)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(p.inkPrimary))
            }
            .padding(.top, 26)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider().overlay(p.borderHairline)

            if let item = activeItem {
                VStack(spacing: 14) {
                    // Circular High-Acuity Magnifier Lens (256x256 pt)
                    opticalLensViewport(item: item, palette: p)

                    // Zoom Preset Pills (2.5x / 3.0x / 4.0x) + Continuous Slider
                    HStack(spacing: 8) {
                        ForEach([2.5, 3.0, 4.0], id: \.self) { preset in
                            let isSelected = abs(magnification - CGFloat(preset)) < 0.08
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                                    magnification = CGFloat(preset)
                                }
                                AtelierHaptics.drawerTransition()
                            } label: {
                                Text(String(format: "%.1f×", preset))
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(isSelected ? Color.white : p.inkPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? p.accentLeather : p.surfaceInset)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        Slider(value: $magnification, in: 2.5...4.0)
                            .tint(p.accentLeather)
                    }

                    // Interactive Garment Navigator Minimap + Textile Telemetry
                    HStack(spacing: 12) {
                        overviewReticleMinimap(item: item, palette: p)
                            .frame(width: 96, height: 96)

                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(item.material.colorName) · \(item.material.fabricType.displayLabel)")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(p.inkPrimary)
                                .lineLimit(1)

                            Text(String(
                                format: "OKLCH L %.2f · C %.3f · H %.0f°",
                                item.material.oklchPrimary.l,
                                item.material.oklchPrimary.c,
                                item.material.oklchPrimary.h
                            ))
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(p.accentNavy)

                            Text(String(
                                format: "Sheen %.0f%% · Roughness %.0f%%",
                                item.material.sheen * 100,
                                item.material.roughness * 100
                            ))
                            .font(AtelierTypography.caption)
                            .foregroundStyle(p.inkSecondary)

                            Text("Drag lens or minimap to inspect weave · Press Space to close")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(p.inkTertiary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(p.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.borderHairline, lineWidth: 1))
                }
                .padding(16)
                .task(id: "\(item.id)-\(item.primaryMediaAsset?.blake3Hash ?? "swatch")") {
                    if let asset = item.primaryMediaAsset {
                        fullResImage = await store.loadThumbnail(for: asset, preferredWidthPx: 2400)
                    } else {
                        fullResImage = nil
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(p.inkTertiary)
                    Text("Inspect any piece in your Closet and press Space to examine stitching, grain, and textile weave at up to 4.0× magnification.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(p.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(p.surfaceElevated.opacity(p.isDark ? 0.88 : 0.94))
        .environment(\.atelierPalette, p)
    }

    private func opticalLensViewport(item: ItemRecord, palette p: AtelierPalette) -> some View {
        let lensDiameter: CGFloat = 258
        let offsetX = (0.5 - normalizedFocus.x) * lensDiameter * (magnification - 1.0)
        let offsetY = (0.5 - normalizedFocus.y) * lensDiameter * (magnification - 1.0)

        return ZStack {
            Group {
                if let img = fullResImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: lensDiameter, height: lensDiameter)
                        .scaleEffect(magnification)
                        .offset(x: offsetX, y: offsetY)
                } else {
                    proceduralTextileWeaveFallback(item: item, diameter: lensDiameter)
                        .scaleEffect(magnification * 0.72)
                        .offset(x: offsetX * 0.5, y: offsetY * 0.5)
                }
            }
            .frame(width: lensDiameter, height: lensDiameter)
            .clipShape(Circle())

            // Precision Optical Crosshair Reticle & Brass/Walnut Bezel
            Circle()
                .strokeBorder(p.accentLeather.opacity(0.85), lineWidth: 3)
                .frame(width: lensDiameter, height: lensDiameter)

            Circle()
                .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
                .frame(width: lensDiameter - 10, height: lensDiameter - 10)

            Path { path in
                let c = lensDiameter * 0.5
                path.move(to: CGPoint(x: c - 18, y: c))
                path.addLine(to: CGPoint(x: c + 18, y: c))
                path.move(to: CGPoint(x: c, y: c - 18))
                path.addLine(to: CGPoint(x: c, y: c + 18))
            }
            .stroke(Color.white.opacity(0.55), lineWidth: 0.8)
            .frame(width: lensDiameter, height: lensDiameter)
        }
        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let nx = min(max(value.location.x / lensDiameter, 0.05), 0.95)
                    let ny = min(max(value.location.y / lensDiameter, 0.05), 0.95)
                    normalizedFocus = CGPoint(x: nx, y: ny)
                }
        )
    }

    private func overviewReticleMinimap(item: ItemRecord, palette p: AtelierPalette) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let boxSize = max(18, w / magnification)

            ZStack {
                if let img = fullResImage {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: h)
                        .clipped()
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                        .atelierMaterialSwatch(
                            fabricType: item.material.fabricType,
                            sheen: item.material.sheen,
                            roughness: item.material.roughness
                        )
                }

                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.white, lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 4).fill(p.accentLeather.opacity(0.22)))
                    .frame(width: boxSize, height: boxSize)
                    .position(x: normalizedFocus.x * w, y: normalizedFocus.y * h)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(p.borderStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let nx = min(max(value.location.x / w, 0.05), 0.95)
                        let ny = min(max(value.location.y / h, 0.05), 0.95)
                        normalizedFocus = CGPoint(x: nx, y: ny)
                    }
            )
        }
    }

    private func proceduralTextileWeaveFallback(item: ItemRecord, diameter: CGFloat) -> some View {
        let baseColor = OklchColorEngine.color(from: item.material.oklchPrimary)
        return ZStack {
            Rectangle()
                .fill(baseColor)
                .atelierMaterialSwatch(
                    fabricType: item.material.fabricType,
                    sheen: item.material.sheen,
                    roughness: item.material.roughness
                )

            Canvas { ctx, size in
                let step: CGFloat = 8
                var y: CGFloat = 0
                while y < size.height {
                    var x: CGFloat = 0
                    while x < size.width {
                        let rect = CGRect(x: x, y: y, width: 4, height: 2)
                        ctx.fill(Path(rect), with: .color(.white.opacity(0.11)))
                        let vRect = CGRect(x: x + 4, y: y + 3, width: 2, height: 4)
                        ctx.fill(Path(vRect), with: .color(.black.opacity(0.14)))
                        x += step
                    }
                    y += step
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }
}
