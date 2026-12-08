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

                // Watchlist Acquisition Simulator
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

    // MARK: - Watchlist Acquisition Simulator (`simulateWatchlistAcquisition`)

    private var watchlistSimulatorCard: some View {
        let candidate = store.items.first(where: { $0.id == selectedWatchlistCandidateId })
        let report = simulationReport

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Watchlist Acquisition Simulator")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Evaluate visual redundancy, unlocked outfit pairings, and 24-month CPW amortization before purchasing.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }

                Spacer()

                Picker("Candidate", selection: $selectedWatchlistCandidateId) {
                    ForEach(watchlistCandidates, id: \.id) { item in
                        Text("\(item.name) (\(item.status.displayLabel))").tag(item.id)
                    }
                }
                .frame(width: 280)
            }

            if let candidate = candidate {
                let redundancy = report.map { Double($0.visualRedundancyPct) } ?? computeLocalRedundancyPct(for: candidate)
                let unlocked = report.map { Int($0.unlockedOutfitCount) } ?? computeLocalUnlockedOutfits(for: candidate)
                let monthlyWears = report.map { Double($0.projectedMonthlyWears) } ?? 3.2
                let summaryText: String = {
                    if let r = report, !r.recommendationSummary.isEmpty {
                        return r.recommendationSummary
                    }
                    return redundancy < 35.0
                        ? "Low chromatic overlap with existing \(candidate.category.displayLabel.lowercased()) — unlocks \(unlocked) fresh three-piece pairings."
                        : "Moderate palette overlap detected; consider whether textile weight differentiates this piece."
                }()

                HStack(spacing: 14) {
                    simulatorMetricBox(
                        label: "VISUAL REDUNDANCY",
                        value: String(format: "%.0f%%", redundancy),
                        tint: redundancy > 65 ? palette.dangerCrimson : palette.statusEmerald
                    )
                    simulatorMetricBox(
                        label: "UNLOCKED OUTFITS",
                        value: "+\(unlocked)",
                        tint: palette.accentNavy
                    )
                    simulatorMetricBox(
                        label: "EST. VELOCITY",
                        value: String(format: "%.1f wears/mo", max(0.5, monthlyWears)),
                        tint: palette.accentLeather
                    )
                    simulatorMetricBox(
                        label: "24-MO PROJECTED CPW",
                        value: projected24MonthCpwLabel(for: candidate, monthlyWears: max(0.5, monthlyWears)),
                        tint: palette.inkPrimary
                    )
                }

                Text(summaryText)
                    .font(AtelierTypography.body)
                    .foregroundStyle(palette.inkSecondary)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
            }
        }
        .padding(18)
        .atelierCard(cornerRadius: 14)
    }

    private func simulatorMetricBox(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AtelierTypography.sectionEyebrow)
                .foregroundStyle(palette.inkSecondary)
            Text(value)
                .font(AtelierTypography.serif(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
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
        guard !candidateId.isEmpty else {
            simulationReport = nil
            return
        }
        let report = store.simulateWatchlistCandidate(itemId: candidateId)
        if let report = report, (!report.recommendationSummary.isEmpty || report.unlockedOutfitCount > 0 || report.visualRedundancyPct > 0) {
            simulationReport = report
        } else {
            simulationReport = nil
        }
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
