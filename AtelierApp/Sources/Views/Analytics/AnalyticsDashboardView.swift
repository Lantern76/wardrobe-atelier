import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

private struct ChromaticWheelSector: Identifiable {
    let id: Int
    let hueCenterDeg: Double
    let count: Int
    let displayColor: Color
}

public struct AnalyticsDashboardView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var selectedWatchlistCandidateId: String = ""
    @State private var simulationReport: WatchlistSimulationReport? = nil
    @State private var vlmCritiqueText: String = ""
    @State private var isEvaluatingVLM: Bool = false

    public init(store: AtelierStore) {
        self.store = store
    }

    private var watchlistCandidates: [ItemRecord] {
        let watch = store.items.filter { $0.status == .watchlist }
        return watch.isEmpty ? store.items : watch
    }

    private var resolvedHueSectors: [ChromaticWheelSector] {
        if let wheel = store.analyticsSnapshot?.chromaticHueWheel,
           wheel.contains(where: { $0.count > 0 }) {
            return wheel.map { entry in
                ChromaticWheelSector(
                    id: Int(entry.binIndex),
                    hueCenterDeg: Double(entry.hueCenterDeg),
                    count: Int(entry.count),
                    displayColor: OklchColorEngine.displayP3Color(
                        l: palette.isDark ? 0.66 : 0.54,
                        c: 0.12,
                        hDegrees: Double(entry.hueCenterDeg)
                    )
                )
            }
        }

        // Live perceptual 12-sector OKLCH binning from displayed items
        var counts = Array(repeating: 0, count: 12)
        for item in store.displayedItemsSource {
            let normalizedHue = fmod(Double(item.material.oklchPrimary.h) + 360.0, 360.0)
            let bin = min(11, max(0, Int(floor(normalizedHue / 30.0))))
            counts[bin] += 1
        }
        return (0..<12).map { idx in
            let centerHue = Double(idx) * 30.0 + 15.0
            return ChromaticWheelSector(
                id: idx,
                hueCenterDeg: centerHue,
                count: counts[idx],
                displayColor: OklchColorEngine.displayP3Color(
                    l: palette.isDark ? 0.66 : 0.54,
                    c: 0.125,
                    hDegrees: centerHue
                )
            )
        }
    }

    public var body: some View {
        let financials = store.computeVerifiedFinancialSummary()
        let totalCareDone = store.displayedItemsSource.reduce(0) { $0 + $1.care.completedTaskIds.count }

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Top Telemetry Row
                HStack(spacing: 12) {
                    miniStatCard(
                        title: "TOTAL WEARS LOGGED",
                        value: "\(store.totalLoggedWearsCount)",
                        detail: "Event-sourced wear telemetry"
                    )
                    miniStatCard(
                        title: "RETAIL SAVINGS",
                        value: financials.formattedRetailSavings.isEmpty ? "$0.00" : financials.formattedRetailSavings,
                        detail: "Verified discount off MSRP",
                        tint: palette.statusEmerald
                    )
                    miniStatCard(
                        title: "SHIPPING & DUTIES",
                        value: financials.formattedDutiesAndShipping,
                        detail: "Courier & customs overhead"
                    )
                    miniStatCard(
                        title: "CARE CHECKS",
                        value: "\(totalCareDone)",
                        detail: "Completed maintenance tasks",
                        tint: palette.accentLeather
                    )
                }

                // Chromatic OKLCH Hue-Ring + Category & Seasonality Breakdown
                HStack(alignment: .top, spacing: 16) {
                    oklchChromaticHueRingCard
                        .frame(width: 350)

                    compositionAndSeasonalityCard
                        .frame(maxWidth: .infinity)
                }

                // 2D UMAP Multimodal Style & Chromatic Constellation
                if !store.displayedItemsSource.isEmpty {
                    StyleConstellationView(store: store)
                }

                // Watchlist "Before You Buy" Acquisition Simulator
                if !store.items.isEmpty {
                    watchlistSimulatorCard
                }

                // CPW Amortization Leaderboard & Valuation Ledger
                cpwLeaderboardLedgerCard
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
        }
        .onAppear {
            syncSimulatorSelection()
        }
        .onChange(of: selectedWatchlistCandidateId) { _, newId in
            refreshSimulation(for: newId)
        }
        .onChange(of: store.items.count) { _, _ in
            syncSimulatorSelection()
        }
    }

    private func miniStatCard(title: String, value: String, detail: String, tint: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.5)
                .foregroundStyle(palette.inkSecondary)
            Text(value)
                .font(AtelierTypography.serif(size: 21, weight: .bold).monospacedDigit())
                .foregroundStyle(tint ?? palette.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkTertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .atelierCard(cornerRadius: 13)
    }

    // MARK: - OKLCH Chromatic Hue-Ring (`Canvas`)

    private var oklchChromaticHueRingCard: some View {
        let sectors = resolvedHueSectors
        let maxBinCount = max(1, sectors.map(\.count).max() ?? 1)
        let activeHueCount = sectors.filter { $0.count > 0 }.count

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("OKLCH Chromatic Hue-Ring")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text("Perceptual Display-P3 hue balance across \(store.displayedItemsSource.count) pieces.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }

            ZStack {
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let innerRadius: CGFloat = 46
                    let maxOuterRadius: CGFloat = min(size.width, size.height) / 2 - 10
                    let sweepDeg: Double = 26.0

                    for sector in sectors {
                        let startAngle = Angle.degrees(sector.hueCenterDeg - sweepDeg / 2.0 - 90.0)
                        let endAngle = Angle.degrees(sector.hueCenterDeg + sweepDeg / 2.0 - 90.0)

                        // Background guide ring sector
                        var trackPath = Path()
                        trackPath.addArc(center: center, radius: maxOuterRadius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                        trackPath.addArc(center: center, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
                        trackPath.closeSubpath()
                        context.fill(trackPath, with: .color(sector.displayColor.opacity(palette.isDark ? 0.14 : 0.10)))

                        guard sector.count > 0 else { continue }
                        let normalized = CGFloat(sector.count) / CGFloat(maxBinCount)
                        let activeOuter = innerRadius + max(12, (maxOuterRadius - innerRadius) * normalized)

                        var activePath = Path()
                        activePath.addArc(center: center, radius: activeOuter, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                        activePath.addArc(center: center, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
                        activePath.closeSubpath()

                        context.fill(activePath, with: .color(sector.displayColor))
                    }
                }
                .frame(height: 215)

                VStack(spacing: 1) {
                    Text("\(activeHueCount)/12")
                        .font(AtelierTypography.serif(size: 20, weight: .bold).monospacedDigit())
                        .foregroundStyle(palette.inkPrimary)
                    Text("Hue Bands")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }
            }

            // Dominant Garment Swatches Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.displayedItemsSource.prefix(10), id: \.id) { item in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                                .frame(width: 9, height: 9)
                            Text(item.material.colorName)
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.inkSecondary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(palette.surfaceInset))
                    }
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    // MARK: - Category, Status & Seasonality Distribution

    private var compositionAndSeasonalityCard: some View {
        let total = max(1, store.displayedItemsSource.count)
        let categoryRows: [(GarmentCategory, Int)] = GarmentCategory.allOrder.compactMap { cat in
            let c = store.displayedItemsSource.filter { $0.category == cat }.count
            return c > 0 ? (cat, c) : nil
        }
        let seasonRows: [(SeasonTag, Int)] = SeasonTag.allOrder.map { seas in
            (seas, store.displayedItemsSource.filter { $0.season == seas }.count)
        }

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Wardrobe Composition & Seasonality")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text("Distribution across sartorial categories and seasonal weights.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 9) {
                Text("BY CATEGORY")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)

                if categoryRows.isEmpty {
                    Text("Add pieces to inspect category balance.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkTertiary)
                } else {
                    ForEach(categoryRows, id: \.0) { cat, count in
                        distributionBarRow(
                            label: cat.displayLabel,
                            count: count,
                            fraction: CGFloat(count) / CGFloat(total),
                            tint: palette.accentNavy
                        )
                    }
                }
            }

            Divider().overlay(palette.borderHairline)

            VStack(alignment: .leading, spacing: 9) {
                Text("BY SEASONAL WEIGHT")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)

                ForEach(seasonRows, id: \.0) { seas, count in
                    distributionBarRow(
                        label: seas.displayLabel,
                        count: count,
                        fraction: CGFloat(count) / CGFloat(total),
                        tint: palette.accentLeather
                    )
                }
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func distributionBarRow(label: String, count: Int, fraction: CGFloat, tint: Color) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(AtelierTypography.captionMedium)
                .foregroundStyle(palette.inkPrimary)
                .frame(width: 120, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.surfaceInset)
                        .frame(height: 8)
                    Capsule()
                        .fill(tint)
                        .frame(width: count > 0 ? max(8, geo.size.width * fraction) : 0, height: 8)
                }
            }
            .frame(height: 8)

            Text("\(count)")
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkSecondary)
                .frame(width: 32, alignment: .trailing)
        }
    }

    // MARK: - Watchlist "Before You Buy" Acquisition Simulator

    private var watchlistSimulatorCard: some View {
        let candidate = store.items.first(where: { $0.id == selectedWatchlistCandidateId })
        let report = simulationReport

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Watchlist \"Before You Buy\" Acquisition Simulator")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Evaluate visual redundancy, closest owned peers, unlocked outfit pairings, 24-month CPW trajectory, and on-device VLM Archivist critique.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Picker("Candidate", selection: $selectedWatchlistCandidateId) {
                    ForEach(watchlistCandidates, id: \.id) { item in
                        Text("\(item.name) (\(item.status.displayLabel))").tag(item.id)
                    }
                }
                .frame(width: 290)
            }

            if let candidate = candidate {
                let effectiveReport = buildEffectiveSimulationReport(for: candidate, base: report)
                let redundancy = Double(effectiveReport.visualRedundancyPct)
                let unlocked = Int(effectiveReport.unlockedOutfitCount)
                let monthlyWears = max(0.5, Double(effectiveReport.projectedMonthlyWears))
                let closestPeers = resolveClosestPeerItems(for: candidate, report: effectiveReport)

                HStack(spacing: 12) {
                    redundancyGaugeBox(redundancyPct: redundancy)
                    simulatorMetricBox(
                        label: "UNLOCKED HARMONIOUS OUTFITS",
                        value: "+\(unlocked)",
                        subtitle: "Cross-category 3-piece pairings",
                        tint: palette.accentNavy
                    )
                    simulatorMetricBox(
                        label: "PROJECTED VELOCITY",
                        value: String(format: "%.1f wears/mo", monthlyWears),
                        subtitle: "Seasonally adjusted rotation",
                        tint: palette.accentLeather
                    )
                    simulatorMetricBox(
                        label: "24-MO AMORTIZED CPW",
                        value: projected24MonthCpwLabel(for: candidate, monthlyWears: monthlyWears),
                        subtitle: "Terminal 2-year cost/wear",
                        tint: palette.inkPrimary
                    )
                }

                // 24-Month Projected CPW Amortization Curve + Closest Existing Items
                HStack(alignment: .top, spacing: 14) {
                    cpwAmortizationCurveCard(candidate: candidate, points: effectiveReport.cpwCurve24m)
                        .frame(maxWidth: .infinity)

                    closestExistingPeersCard(peers: closestPeers, candidateCategory: candidate.category)
                        .frame(width: 285)
                }

                // On-Device VLM Archivist Critique Banner
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accentLeather)
                        Text("ON-DEVICE ARCHIVIST & VLM CRITIQUE")
                            .font(AtelierTypography.sectionEyebrow)
                            .tracking(0.6)
                            .foregroundStyle(palette.accentLeather)
                        if isEvaluatingVLM {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Spacer()
                    }

                    Text(vlmCritiqueText.isEmpty ? effectiveReport.recommendationSummary : vlmCritiqueText)
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func redundancyGaugeBox(redundancyPct: Double) -> some View {
        let clamped = min(max(redundancyPct, 0.0), 100.0)
        let gaugeTint: Color = clamped > 65 ? palette.dangerCrimson : (clamped > 38 ? palette.accentLeather : palette.statusEmerald)

        return HStack(spacing: 11) {
            ZStack {
                Circle()
                    .stroke(gaugeTint.opacity(0.18), lineWidth: 5)
                    .frame(width: 42, height: 42)

                Circle()
                    .trim(from: 0.0, to: CGFloat(clamped / 100.0))
                    .stroke(gaugeTint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 42, height: 42)

                Text(String(format: "%.0f%%", clamped))
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkPrimary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("VISUAL REDUNDANCY")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)
                Text(clamped > 65 ? "High Overlap" : (clamped > 38 ? "Moderate Overlap" : "Distinct Addition"))
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(gaugeTint)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func simulatorMetricBox(label: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(AtelierTypography.sectionEyebrow)
                .foregroundStyle(palette.inkSecondary)
                .lineLimit(1)
            Text(value)
                .font(AtelierTypography.serif(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(subtitle)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkTertiary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func cpwAmortizationCurveCard(candidate: ItemRecord, points: [CpwProjectionPoint]) -> some View {
        let cur = candidate.financials.currency
        let maxCpw = max(1, points.map(\.projectedCpwMinor).max() ?? 1)
        let minCpw = points.map(\.projectedCpwMinor).min() ?? 0
        let firstLabel = points.first.map { cur.formatMinor($0.projectedCpwMinor) } ?? "—"
        let lastLabel = points.last.map { cur.formatMinor($0.projectedCpwMinor) } ?? "—"

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("24-MONTH COST-PER-WEAR AMORTIZATION CURVE")
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text("Month 1: \(firstLabel) → Month 24: \(lastLabel)")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.accentNavy)
            }

            Canvas { context, size in
                guard points.count >= 2 else { return }
                let padL: CGFloat = 10
                let padR: CGFloat = 10
                let padT: CGFloat = 10
                let padB: CGFloat = 20
                let plotW = max(20, size.width - padL - padR)
                let plotH = max(20, size.height - padT - padB)
                let valSpan = CGFloat(max(1, maxCpw - minCpw))
                let maxMonth = CGFloat(max(1, points.map(\.monthOffset).max() ?? 24))

                // Horizontal guide lines
                for frac in [0.0, 0.5, 1.0] as [CGFloat] {
                    let y = padT + plotH * frac
                    var grid = Path()
                    grid.move(to: CGPoint(x: padL, y: y))
                    grid.addLine(to: CGPoint(x: padL + plotW, y: y))
                    context.stroke(grid, with: .color(palette.borderHairline.opacity(0.65)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                }

                let coords: [CGPoint] = points.map { pt in
                    let xFrac = CGFloat(pt.monthOffset) / maxMonth
                    let yNorm = CGFloat(pt.projectedCpwMinor - minCpw) / valSpan
                    return CGPoint(
                        x: padL + xFrac * plotW,
                        y: padT + (1.0 - yNorm) * plotH
                    )
                }

                var curvePath = Path()
                curvePath.move(to: coords[0])
                for pt in coords.dropFirst() {
                    curvePath.addLine(to: pt)
                }

                var areaPath = curvePath
                if let lastPt = coords.last, let firstPt = coords.first {
                    areaPath.addLine(to: CGPoint(x: lastPt.x, y: padT + plotH))
                    areaPath.addLine(to: CGPoint(x: firstPt.x, y: padT + plotH))
                    areaPath.closeSubpath()
                }

                context.fill(
                    areaPath,
                    with: .linearGradient(
                        Gradient(colors: [palette.accentNavy.opacity(0.26), palette.accentNavy.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: padT),
                        endPoint: CGPoint(x: 0, y: padT + plotH)
                    )
                )
                context.stroke(curvePath, with: .color(palette.accentNavy), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                for milestone in [1, 6, 12, 18, 24] as [UInt32] {
                    if let idx = points.firstIndex(where: { $0.monthOffset == milestone }) {
                        let c = coords[idx]
                        let dot = CGRect(x: c.x - 3.2, y: c.y - 3.2, width: 6.4, height: 6.4)
                        context.fill(Path(ellipseIn: dot), with: .color(palette.surfaceElevated))
                        context.stroke(Path(ellipseIn: dot), with: .color(palette.accentNavy), lineWidth: 1.8)
                    }
                }
            }
            .frame(height: 138)

            HStack {
                Text("1m")
                Spacer()
                Text("6m")
                Spacer()
                Text("12m")
                Spacer()
                Text("18m")
                Spacer()
                Text("24m")
            }
            .font(AtelierTypography.monoSmall)
            .foregroundStyle(palette.inkTertiary)
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func closestExistingPeersCard(peers: [ItemRecord], candidateCategory: GarmentCategory) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("CLOSEST OWNED PEERS")
                .font(AtelierTypography.sectionEyebrow)
                .foregroundStyle(palette.inkSecondary)

            if peers.isEmpty {
                Text("No existing owned \(candidateCategory.displayLabel.lowercased()) overlap with this candidate.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkTertiary)
                    .padding(.vertical, 12)
            } else {
                ForEach(peers.prefix(3), id: \.id) { peer in
                    Button {
                        store.openInspectionDrawer(for: peer.id)
                    } label: {
                        HStack(spacing: 9) {
                            PeerMiniThumbnailView(store: store, item: peer)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(peer.name)
                                    .font(AtelierTypography.captionMedium)
                                    .foregroundStyle(palette.inkPrimary)
                                    .lineLimit(1)
                                Text("\(peer.brand) · \(peer.wearCount)w")
                                    .font(AtelierTypography.microBadge)
                                    .foregroundStyle(palette.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    // MARK: - CPW Amortization Leaderboard & Landed-Cost Ledger

    private var cpwLeaderboardLedgerCard: some View {
        let sortedItems = store.displayedItemsSource.sorted { lhs, rhs in
            if lhs.approxUsdValue != rhs.approxUsdValue {
                return lhs.approxUsdValue > rhs.approxUsdValue
            }
            return lhs.wearCount > rhs.wearCount
        }

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Valuation, Landed-Cost & Cost-Per-Wear Ledger")
                    .font(AtelierTypography.editorialTitle)
                    .foregroundStyle(palette.inkPrimary)
                Text("Click any piece to open the Inspection Drawer or log wears directly from the ledger.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
            }

            if sortedItems.isEmpty {
                Text("No wardrobe items yet. Add pieces or import a backup to calculate cost-per-wear amortization.")
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.vertical, 16)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("PIECE")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("MAKER")
                            .frame(width: 145, alignment: .leading)
                        Text("STATUS")
                            .frame(width: 92, alignment: .leading)
                        Text("PAID")
                            .frame(width: 92, alignment: .trailing)
                        Text("LANDED")
                            .frame(width: 112, alignment: .trailing)
                        Text("WEARS")
                            .frame(width: 92, alignment: .center)
                        Text("CPW")
                            .frame(width: 94, alignment: .trailing)
                    }
                    .font(AtelierTypography.sectionEyebrow)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.surfaceInset)

                    Divider().overlay(palette.borderHairline)

                    ForEach(sortedItems, id: \.id) { item in
                        HStack(spacing: 12) {
                            Button {
                                store.openInspectionDrawer(for: item.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                                        .frame(width: 9, height: 9)
                                    Text(item.name)
                                        .font(AtelierTypography.bodyMedium)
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
                                .frame(width: 145, alignment: .leading)

                            GarmentStatusBadge(status: item.status)
                                .frame(width: 92, alignment: .leading)

                            Text(item.financials.currency.formatMinor(item.financials.priceMinor))
                                .font(AtelierTypography.ledgerNumber)
                                .foregroundStyle(palette.inkPrimary)
                                .frame(width: 92, alignment: .trailing)

                            Text(item.financials.currency.formatMinor(item.effectiveLandedMinor ?? item.financials.priceMinor))
                                .font(AtelierTypography.ledgerNumber)
                                .foregroundStyle(palette.inkSecondary)
                                .frame(width: 112, alignment: .trailing)

                            HStack(spacing: 5) {
                                Button {
                                    store.decrementWear(for: item.id)
                                } label: {
                                    Text("−")
                                        .font(AtelierTypography.monoSmall)
                                        .foregroundStyle(palette.inkSecondary)
                                        .frame(width: 20, height: 20)
                                        .background(RoundedRectangle(cornerRadius: 4).fill(palette.surfaceInset))
                                }
                                .buttonStyle(.plain)
                                .disabled(item.wearCount == 0)
                                .opacity(item.wearCount == 0 ? 0.35 : 1.0)

                                Text("\(item.wearCount)")
                                    .font(AtelierTypography.ledgerNumber)
                                    .foregroundStyle(palette.inkPrimary)
                                    .frame(minWidth: 20)

                                Button {
                                    store.logWear(for: item.id)
                                } label: {
                                    Text("+")
                                        .font(AtelierTypography.monoSmall)
                                        .foregroundStyle(palette.canvas)
                                        .frame(width: 20, height: 20)
                                        .background(RoundedRectangle(cornerRadius: 4).fill(palette.inkPrimary))
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(width: 92, alignment: .center)

                            Text(item.costPerWearMinor.map { item.financials.currency.formatMinor($0) } ?? "—")
                                .font(AtelierTypography.ledgerNumber)
                                .foregroundStyle(palette.accentNavy)
                                .frame(width: 94, alignment: .trailing)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                        Divider().overlay(palette.borderHairline.opacity(0.6))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    // MARK: - Simulator Helpers

    private func syncSimulatorSelection() {
        if selectedWatchlistCandidateId.isEmpty || !watchlistCandidates.contains(where: { $0.id == selectedWatchlistCandidateId }) {
            selectedWatchlistCandidateId = watchlistCandidates.first?.id ?? ""
        }
        refreshSimulation(for: selectedWatchlistCandidateId)
    }

    private func refreshSimulation(for candidateId: String) {
        guard !candidateId.isEmpty,
              let candidate = store.items.first(where: { $0.id == candidateId }) else {
            simulationReport = nil
            vlmCritiqueText = ""
            return
        }
        let report = store.simulateWatchlistCandidate(itemId: candidateId)
        if let report = report, (!report.recommendationSummary.isEmpty || report.unlockedOutfitCount > 0 || report.visualRedundancyPct > 0 || !report.cpwCurve24m.isEmpty) {
            simulationReport = report
        } else {
            simulationReport = nil
        }

        let effective = buildEffectiveSimulationReport(for: candidate, base: simulationReport)
        vlmCritiqueText = ""
        isEvaluatingVLM = true
        Task { @MainActor in
            let critique = await SemanticIntelligenceEngine.evaluateWatchlistWithVLM(
                candidate: candidate,
                baseReport: effective
            )
            if selectedWatchlistCandidateId == candidateId {
                vlmCritiqueText = critique
                isEvaluatingVLM = false
            }
        }
    }

    private func buildEffectiveSimulationReport(
        for candidate: ItemRecord,
        base: WatchlistSimulationReport?
    ) -> WatchlistSimulationReport {
        let redundancy = (base.map { $0.visualRedundancyPct > 0 ? Double($0.visualRedundancyPct) : nil } ?? nil)
            ?? computeLocalRedundancyPct(for: candidate)
        let unlocked = (base.map { $0.unlockedOutfitCount > 0 ? Int($0.unlockedOutfitCount) : nil } ?? nil)
            ?? computeLocalUnlockedOutfits(for: candidate)
        let monthlyWears = (base.map { $0.projectedMonthlyWears > 0 ? Double($0.projectedMonthlyWears) : nil } ?? nil)
            ?? 3.2

        let curve: [CpwProjectionPoint] = {
            if let existing = base?.cpwCurve24m, !existing.isEmpty {
                return existing
            }
            let landed = candidate.effectiveLandedMinor ?? candidate.financials.priceMinor ?? 25000
            return (1...24).map { month in
                let wears = Float(max(1.0, monthlyWears * Double(month)))
                let cpw = Int64((Double(landed) / Double(wears)).rounded())
                return CpwProjectionPoint(
                    monthOffset: UInt32(month),
                    projectedWears: wears,
                    projectedCpwMinor: cpw
                )
            }
        }()

        let peerIds: [String] = {
            if let ids = base?.closestExistingItemIds, !ids.isEmpty {
                return ids
            }
            return computeLocalClosestPeers(for: candidate).map(\.id)
        }()

        let summary: String = {
            if let s = base?.recommendationSummary, !s.isEmpty {
                return s
            }
            return redundancy < 35.0
                ? "Low chromatic overlap with existing \(candidate.category.displayLabel.lowercased()) — unlocks \(unlocked) fresh three-piece pairings."
                : "Moderate palette overlap detected; consider whether textile weight differentiates this piece."
        }()

        return WatchlistSimulationReport(
            candidateItemId: candidate.id,
            visualRedundancyPct: Float(redundancy),
            closestExistingItemIds: peerIds,
            unlockedOutfitCount: UInt32(max(0, unlocked)),
            projectedMonthlyWears: Float(monthlyWears),
            cpwCurve24m: curve,
            recommendationSummary: summary
        )
    }

    private func resolveClosestPeerItems(for candidate: ItemRecord, report: WatchlistSimulationReport) -> [ItemRecord] {
        let resolved = report.closestExistingItemIds.compactMap { id in
            store.items.first(where: { $0.id == id && $0.id != candidate.id })
        }
        if !resolved.isEmpty {
            return resolved
        }
        return computeLocalClosestPeers(for: candidate)
    }

    private func computeLocalClosestPeers(for candidate: ItemRecord) -> [ItemRecord] {
        let cOk = candidate.material.oklchPrimary
        let cRad = Double(cOk.h) * .pi / 180.0
        let cA = Double(cOk.c) * cos(cRad)
        let cB = Double(cOk.c) * sin(cRad)

        return store.items
            .filter { $0.id != candidate.id && $0.status != .watchlist }
            .sorted { lhs, rhs in
                let lCatPenalty = lhs.category == candidate.category ? 0.0 : 0.25
                let rCatPenalty = rhs.category == candidate.category ? 0.0 : 0.25
                let lDist = oklabDistance(lhs.material.oklchPrimary, targetL: Double(cOk.l), targetA: cA, targetB: cB) + lCatPenalty
                let rDist = oklabDistance(rhs.material.oklchPrimary, targetL: Double(cOk.l), targetA: cA, targetB: cB) + rCatPenalty
                return lDist < rDist
            }
            .prefix(3)
            .map { $0 }
    }

    private func oklabDistance(_ ok: OklchColor, targetL: Double, targetA: Double, targetB: Double) -> Double {
        let rad = Double(ok.h) * .pi / 180.0
        let a = Double(ok.c) * cos(rad)
        let b = Double(ok.c) * sin(rad)
        let dl = Double(ok.l) - targetL
        let da = a - targetA
        let db = b - targetB
        return sqrt(dl * dl + da * da + db * db)
    }

    private func computeLocalRedundancyPct(for candidate: ItemRecord) -> Double {
        let peers = store.items.filter { $0.id != candidate.id && $0.category == candidate.category && $0.status != .watchlist }
        guard !peers.isEmpty else { return 8.0 }
        let minHueDiff = peers.map { peer -> Double in
            let diff = abs(Double(peer.material.oklchPrimary.h) - Double(candidate.material.oklchPrimary.h))
            return min(diff, 360.0 - diff)
        }.min() ?? 90.0
        return max(10.0, min(88.0, 90.0 - minHueDiff * 0.65))
    }

    private func computeLocalUnlockedOutfits(for candidate: ItemRecord) -> Int {
        let owned = store.items.filter { $0.status == .owned && $0.id != candidate.id }
        let tops = max(1, owned.filter { [.shirts, .knitwear, .outerwear, .tailoring].contains($0.category) }.count)
        let bottoms = max(1, owned.filter { $0.category == .trousers }.count)
        let shoes = max(1, owned.filter { $0.category == .footwear }.count)
        switch candidate.category {
        case .footwear: return tops * bottoms
        case .trousers: return tops * shoes
        default: return bottoms * shoes
        }
    }

    private func projected24MonthCpwLabel(for candidate: ItemRecord, monthlyWears: Double) -> String {
        guard let landed = candidate.effectiveLandedMinor ?? candidate.financials.priceMinor, landed > 0 else {
            return "—"
        }
        let totalWears24m = max(1.0, monthlyWears * 24.0)
        let cpwMinor = Int64((Double(landed) / totalWears24m).rounded())
        return candidate.financials.currency.formatMinor(cpwMinor)
    }
}

private struct PeerMiniThumbnailView: View {
    @ObservedObject var store: AtelierStore
    let item: ItemRecord
    @State private var thumb: NSImage? = nil

    var body: some View {
        ZStack {
            if let img = thumb {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Image(systemName: item.category.sfSymbol)
                            .font(.system(size: 12))
                            .foregroundStyle(item.material.oklchPrimary.l > 0.72 ? Color.black : Color.white)
                    }
            }
        }
        .task(id: item.primaryMediaAsset?.blake3Hash ?? "none") {
            if let asset = item.primaryMediaAsset {
                thumb = await store.loadThumbnail(for: asset, preferredWidthPx: 160)
            }
        }
    }
}
