import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Interactive 2D UMAP Style Constellation

public struct StyleConstellationView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var hoveredItemId: String? = nil
    @State private var highlightedCategory: GarmentCategory? = nil

    public init(store: AtelierStore) {
        self.store = store
    }

    private struct ProjectedNode: Identifiable {
        let id: String
        let rawX: Float
        let rawY: Float
        let normX: CGFloat // 0.0 ... 1.0
        let normY: CGFloat // 0.0 ... 1.0
        let oklch: OklchColor
        let category: GarmentCategory
        let item: ItemRecord?
    }

    private var rawPoints: [UmapConstellationPoint] {
        if let pts = store.analyticsSnapshot?.styleConstellation, !pts.isEmpty {
            return pts
        }
        // Deterministic perceptual OKLab + textile projection fallback when items exist
        return store.displayedItemsSource.map { item in
            let ok = item.material.oklchPrimary
            let hRad = Double(ok.h) * .pi / 180.0
            let okA = Double(ok.c) * cos(hRad) * 3.2
            let okB = Double(ok.c) * sin(hRad) * 3.2
            let catAngle = Double(GarmentCategory.allOrder.firstIndex(of: item.category) ?? 0) * (.pi / 4.0)
            let px = Float(okA + cos(catAngle) * 0.38 + Double(item.material.roughness - 0.5) * 0.25)
            let py = Float(okB + sin(catAngle) * 0.38 + Double(ok.l - 0.5) * 0.45)
            return UmapConstellationPoint(
                itemId: item.id,
                x: px,
                y: py,
                oklch: ok,
                category: item.category
            )
        }
    }

    private var projectedNodes: [ProjectedNode] {
        let pts = rawPoints
        guard !pts.isEmpty else { return [] }

        let xs = pts.map(\.x)
        let ys = pts.map(\.y)
        let minX = xs.min() ?? -1.0
        let maxX = xs.max() ?? 1.0
        let minY = ys.min() ?? -1.0
        let maxY = ys.max() ?? 1.0
        let spanX = max(maxX - minX, 0.001)
        let spanY = max(maxY - minY, 0.001)

        let itemsById = Dictionary(uniqueKeysWithValues: store.displayedItemsSource.map { ($0.id, $0) })

        return pts.enumerated().map { idx, pt in
            let nx: CGFloat
            let ny: CGFloat
            if pts.count == 1 {
                nx = 0.5
                ny = 0.5
            } else {
                // Slight deterministic jitter if two items share identical projected coordinates
                let jitterX = CGFloat(sin(Double(idx) * 2.39996) * 0.015)
                let jitterY = CGFloat(cos(Double(idx) * 2.39996) * 0.015)
                nx = min(max(CGFloat((pt.x - minX) / spanX) + jitterX, 0.04), 0.96)
                ny = min(max(CGFloat((pt.y - minY) / spanY) + jitterY, 0.06), 0.94)
            }
            return ProjectedNode(
                id: pt.itemId,
                rawX: pt.x,
                rawY: pt.y,
                normX: nx,
                normY: ny,
                oklch: pt.oklch,
                category: pt.category,
                item: itemsById[pt.itemId]
            )
        }
    }

    private var inspectedHoverNode: ProjectedNode? {
        let nodes = projectedNodes
        if let hid = hoveredItemId, let hit = nodes.first(where: { $0.id == hid }) {
            return hit
        }
        if let iid = store.inspectedItemId, let hit = nodes.first(where: { $0.id == iid }) {
            return hit
        }
        return nil
    }

    public var body: some View {
        let nodes = projectedNodes
        let embeddedCount = store.displayedItemsSource.filter { ($0.embeddingSiglip2?.isEmpty == false) }.count

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("2D UMAP Style & Chromatic Constellation")
                            .font(AtelierTypography.editorialTitle)
                            .foregroundStyle(palette.inkPrimary)

                        Text("\(embeddedCount)/\(store.displayedItemsSource.count) embedded")
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.accentNavy)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(palette.accentNavy.opacity(0.12)))
                    }
                    Text("Multimodal 768-D aesthetic clusters projected to 2D with perceptual OKLCH swatches and nearest-neighbor affinity filaments.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Button {
                    Task { @MainActor in
                        await store.indexAllMissingEmbeddings()
                    }
                } label: {
                    Label(
                        store.isIndexingEmbeddings ? "Indexing…" : "Refresh Embeddings",
                        systemImage: "sparkles"
                    )
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(store.isIndexingEmbeddings)
            }

            // Category Highlight Filter Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    constellationCategoryPill(nil, label: "All Clusters")
                    ForEach(GarmentCategory.allOrder, id: \.self) { cat in
                        if nodes.contains(where: { $0.category == cat }) {
                            constellationCategoryPill(cat, label: cat.displayLabel)
                        }
                    }
                }
            }

            // Interactive Constellation Viewport
            ZStack(alignment: .topTrailing) {
                GeometryReader { geo in
                    let padX: CGFloat = 34
                    let padY: CGFloat = 30
                    let usableW = max(60, geo.size.width - padX * 2)
                    let usableH = max(60, geo.size.height - padY * 2)

                    ZStack {
                        // 1. Astrolabe Grid & Cluster Filaments Canvas
                        Canvas { context, size in
                            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            let maxR = min(size.width, size.height) * 0.44

                            // Subtle concentric astrolabe rings
                            for frac in [0.35, 0.68, 1.0] as [CGFloat] {
                                let r = maxR * frac
                                let ringRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                                context.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(palette.borderHairline.opacity(0.65)),
                                    style: StrokeStyle(lineWidth: 0.8, dash: [4, 4])
                                )
                            }

                            // Crosshair axes
                            var axes = Path()
                            axes.move(to: CGPoint(x: 16, y: center.y))
                            axes.addLine(to: CGPoint(x: size.width - 16, y: center.y))
                            axes.move(to: CGPoint(x: center.x, y: 16))
                            axes.addLine(to: CGPoint(x: center.x, y: size.height - 16))
                            context.stroke(axes, with: .color(palette.borderHairline.opacity(0.55)), lineWidth: 0.75)

                            // k-NN Affinity Filaments (connect each node to up to 2 nearest neighbors within threshold)
                            let maxFilamentDist = hypot(size.width, size.height) * 0.28
                            for i in 0..<nodes.count {
                                let a = nodes[i]
                                let ptA = CGPoint(x: padX + a.normX * usableW, y: padY + a.normY * usableH)

                                let neighbors = nodes.enumerated()
                                    .filter { $0.offset != i }
                                    .map { (_, b) -> (ProjectedNode, CGPoint, CGFloat) in
                                        let ptB = CGPoint(x: padX + b.normX * usableW, y: padY + b.normY * usableH)
                                        return (b, ptB, hypot(ptA.x - ptB.x, ptA.y - ptB.y))
                                    }
                                    .filter { $0.2 <= maxFilamentDist }
                                    .sorted { $0.2 < $1.2 }
                                    .prefix(2)

                                for (b, ptB, dist) in neighbors {
                                    let isDimmed: Bool = {
                                        if let filterCat = highlightedCategory {
                                            return a.category != filterCat && b.category != filterCat
                                        }
                                        return false
                                    }()
                                    let isHoveredEdge = (hoveredItemId == a.id || hoveredItemId == b.id)
                                    let strength = max(0.08, 1.0 - (dist / maxFilamentDist))
                                    let alpha = isDimmed ? 0.06 : (isHoveredEdge ? 0.62 : Double(strength) * 0.28)

                                    var line = Path()
                                    line.move(to: ptA)
                                    line.addLine(to: ptB)

                                    let colorA = OklchColorEngine.color(from: a.oklch, opacity: alpha)
                                    let colorB = OklchColorEngine.color(from: b.oklch, opacity: alpha)
                                    context.stroke(
                                        line,
                                        with: .linearGradient(
                                            Gradient(colors: [colorA, colorB]),
                                            startPoint: ptA,
                                            endPoint: ptB
                                        ),
                                        lineWidth: isHoveredEdge ? 1.8 : 1.05
                                    )
                                }
                            }
                        }

                        // 2. Interactive Garment Swatch Medallion Nodes
                        ForEach(nodes) { node in
                            let posX = padX + node.normX * usableW
                            let posY = padY + node.normY * usableH
                            let isHovered = hoveredItemId == node.id || store.inspectedItemId == node.id
                            let isMatchesCategory = highlightedCategory == nil || highlightedCategory == node.category
                            let swatch = OklchColorEngine.color(from: node.oklch)

                            Button {
                                store.openInspectionDrawer(for: node.id)
                            } label: {
                                ZStack {
                                    if isHovered {
                                        Circle()
                                            .fill(swatch.opacity(0.28))
                                            .frame(width: 40, height: 40)
                                    }

                                    Circle()
                                        .fill(swatch)
                                        .frame(width: isHovered ? 26 : 21, height: isHovered ? 26 : 21)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(
                                                    isHovered ? palette.accentLeather : Color.white.opacity(0.82),
                                                    lineWidth: isHovered ? 2.0 : 1.25
                                                )
                                        )
                                        .shadow(color: Color.black.opacity(0.22), radius: isHovered ? 6 : 3, x: 0, y: 2)

                                    Image(systemName: node.category.sfSymbol)
                                        .font(.system(size: isHovered ? 11 : 9, weight: .semibold))
                                        .foregroundStyle(node.oklch.l > 0.72 ? Color.black.opacity(0.85) : Color.white)
                                }
                            }
                            .buttonStyle(.plain)
                            .opacity(isMatchesCategory ? 1.0 : 0.24)
                            .position(x: posX, y: posY)
                            .onHover { hovering in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    if hovering {
                                        hoveredItemId = node.id
                                    } else if hoveredItemId == node.id {
                                        hoveredItemId = nil
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(height: 310)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(palette.surfaceInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )

                // Floating Inspection Callout Card
                if let activeNode = inspectedHoverNode {
                    calloutOverlay(for: activeNode)
                        .padding(12)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func constellationCategoryPill(_ cat: GarmentCategory?, label: String) -> some View {
        let active = highlightedCategory == cat
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                highlightedCategory = cat
            }
        } label: {
            HStack(spacing: 5) {
                if let cat = cat {
                    Image(systemName: cat.sfSymbol)
                        .font(.system(size: 10))
                }
                Text(label)
                    .font(AtelierTypography.microBadge)
            }
            .foregroundStyle(active ? Color.white : palette.inkSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(active ? palette.accentNavy : palette.surfaceInset))
            .overlay(Capsule().strokeBorder(active ? palette.accentNavy : palette.borderHairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private func calloutOverlay(for node: ProjectedNode) -> some View {
        let title = node.item?.name ?? node.id
        let subtitle = node.item.map { "\($0.brand) · \($0.material.colorName)" } ?? node.category.displayLabel
        let metricLine: String = {
            guard let item = node.item else {
                return String(format: "UMAP (%.2f, %.2f)", node.rawX, node.rawY)
            }
            let cpw = item.costPerWearMinor.map { " · \($0 > 0 ? item.financials.currency.formatMinor($0) : "—")/w" } ?? ""
            return "\(item.wearCount) wear\(item.wearCount == 1 ? "" : "s")\(cpw)"
        }()

        return HStack(spacing: 10) {
            Circle()
                .fill(OklchColorEngine.color(from: node.oklch))
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1.2))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(1)
                Text(metricLine)
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.accentNavy)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: 260, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.surfaceElevated.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.borderStrong, lineWidth: 1)
        )
        .shadow(color: palette.cardShadow, radius: 8, x: 0, y: 3)
    }
}
