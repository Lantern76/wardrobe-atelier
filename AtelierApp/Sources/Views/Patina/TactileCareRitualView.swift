import SwiftUI
import AppKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Tactile Archival Care Rituals, Cedar-Rest Halo & Conditioning Alerts

public struct TactileCareRitualView: View {
    public let item: ItemRecord
    @ObservedObject public var store: AtelierStore

    @Environment(\.atelierPalette) private var palette

    public init(item: ItemRecord, store: AtelierStore) {
        self.item = item
        self._store = ObservedObject(wrappedValue: store)
    }

    private var liveItem: ItemRecord {
        store.items.first(where: { $0.id == item.id }) ?? item
    }

    public var body: some View {
        let current = liveItem
        let tasks = CareChecklistCatalog.tasks(for: current.category)
        let completedSet = Set(current.care.completedTaskIds)
        let completedCount = tasks.filter { completedSet.contains($0.id) }.count

        VStack(alignment: .leading, spacing: 12) {
            ritualHeader(for: current, completedCount: completedCount, totalCount: tasks.count)

            exposureTelemetryAndQuickWearRow(for: current)

            if current.care.needsConditioningAlert {
                conditioningAlertBanner(for: current, tasks: tasks, completedSet: completedSet)
            }

            VStack(spacing: 8) {
                ForEach(tasks) { task in
                    TactileCareTaskRow(
                        task: task,
                        isCompleted: completedSet.contains(task.id),
                        onToggle: {
                            performCareToggle(for: current, task: task)
                        }
                    )
                }
            }
        }
    }

    // MARK: - Header & Live Cedar-Rest Halo

    private func ritualHeader(for current: ItemRecord, completedCount: Int, totalCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TACTILE CARE RITUALS & CEDAR RECOVERY")
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.inkSecondary)

                    if let lastCondMs = current.care.lastConditionedAtMs {
                        Text("Last conditioned \(AtelierStore.formattedTodayLabel(from: lastCondMs))")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkTertiary)
                    }
                }

                Spacer()

                CedarRestHaloBadge(cedarRestUntilMs: current.care.cedarRestUntilMs, compact: true)

                Text("\(completedCount) / \(totalCount) sealed")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(completedCount == totalCount && totalCount > 0 ? palette.statusEmerald : palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.8)
                    )
            }
        }
    }

    // MARK: - Quick Weather-Aware Wear Logger & Exposure Counters

    private func exposureTelemetryAndQuickWearRow(for current: ItemRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    store.logWear(for: current.id, weather: .clear)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accentLeather)
                        Text("Log Clear Wear")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.borderStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Log +1 dry/clear wear and start cedar rest recovery window")

                Button {
                    store.logWear(for: current.id, weather: .rain)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cloud.rain.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accentNavy)
                        Text("Log Rain Wear")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.accentNavy.opacity(palette.isDark ? 0.16 : 0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.accentNavy.opacity(0.32), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Log +1 wet/rain wear to track moisture conditioning intervals & extended cedar rest")

                Spacer()
            }

            HStack(spacing: 12) {
                Label(
                    "\(current.care.wearsSinceConditioning) wear\(current.care.wearsSinceConditioning == 1 ? "" : "s") since conditioning",
                    systemImage: "figure.walk"
                )
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(palette.inkSecondary)

                if current.care.rainExposuresSinceConditioning > 0 {
                    Label(
                        "\(current.care.rainExposuresSinceConditioning) rain exposure\(current.care.rainExposuresSinceConditioning == 1 ? "" : "s")",
                        systemImage: "drop.fill"
                    )
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.accentLeather)
                }
            }
        }
    }

    // MARK: - Exposure-Driven Conditioning Alert Callout

    private func conditioningAlertBanner(
        for current: ItemRecord,
        tasks: [CareChecklistTask],
        completedSet: Set<String>
    ) -> some View {
        let message = current.care.conditioningAlertMessage
            ?? "Conditioning ritual recommended after recent wear and moisture exposure."
        let pendingConditioningTask = tasks.first(where: { $0.isConditioning && !completedSet.contains($0.id) })

        return HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle()
                    .fill(palette.accentLeather.opacity(palette.isDark ? 0.24 : 0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: "drop.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accentLeather)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Conditioning Ritual Due")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                Text(message)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            if let condTask = pendingConditioningTask {
                Button {
                    performCareToggle(for: current, task: condTask)
                } label: {
                    Text("Condition Now")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(palette.accentLeather)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.accentLeather.opacity(palette.isDark ? 0.14 : 0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.accentLeather.opacity(0.38), lineWidth: 1)
        )
    }

    // MARK: - Care Completion Dispatch

    private func performCareToggle(for current: ItemRecord, task: CareChecklistTask) {
        if store.items.contains(where: { $0.id == current.id }) {
            store.toggleCareTask(for: current.id, task: task)
        } else if let engine = store.engine {
            let nowMs = AtelierStore.currentTimestampMs()
            _ = try? engine.completeCareTask(
                itemId: current.id,
                taskId: task.id,
                isConditioning: task.isConditioning,
                timestampMs: nowMs
            )
            AtelierHaptics.careTaskCompleted()
            store.reloadAllVaultState()
        } else {
            AtelierHaptics.careTaskCompleted()
        }
    }
}

// MARK: - Individual Care Ritual Row (Fountain-Pen Ink Strikethrough + Brass Wax-Seal Stamp)

private struct TactileCareTaskRow: View {
    let task: CareChecklistTask
    let isCompleted: Bool
    let onToggle: () -> Void

    @Environment(\.atelierPalette) private var palette
    @State private var inkTrimProgress: CGFloat
    @State private var sealScale: CGFloat
    @State private var sealRotationDeg: Double
    @State private var sealOpacity: Double
    @State private var isHovering: Bool = false

    init(task: CareChecklistTask, isCompleted: Bool, onToggle: @escaping () -> Void) {
        self.task = task
        self.isCompleted = isCompleted
        self.onToggle = onToggle
        self._inkTrimProgress = State(initialValue: isCompleted ? 1.0 : 0.0)
        self._sealScale = State(initialValue: isCompleted ? 1.0 : 1.75)
        self._sealRotationDeg = State(initialValue: isCompleted ? -4.0 : -18.0)
        self._sealOpacity = State(initialValue: isCompleted ? 1.0 : 0.0)
    }

    var body: some View {
        let brassTint = OklchColorEngine.displayP3Color(
            l: palette.isDark ? 0.76 : 0.56,
            c: 0.125,
            hDegrees: 72
        )

        Button {
            AtelierHaptics.drawerTransition()
            onToggle()
        } label: {
            HStack(spacing: 11) {
                // Left Check / Brass Wax-Seal Medallion Slot
                ZStack {
                    Circle()
                        .strokeBorder(
                            isCompleted ? Color.clear : (isHovering ? brassTint : palette.inkTertiary.opacity(0.55)),
                            lineWidth: 1.35
                        )
                        .frame(width: 22, height: 22)

                    if isCompleted || sealOpacity > 0.01 {
                        EmbossedBrassWaxSealView(isConditioning: task.isConditioning)
                            .frame(width: 25, height: 25)
                            .scaleEffect(sealScale)
                            .rotationEffect(.degrees(sealRotationDeg))
                            .opacity(sealOpacity)
                    }
                }
                .frame(width: 26, height: 26)

                // Task Label with Animated Fountain-Pen Ink Strikethrough
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.label)
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(isCompleted ? palette.inkTertiary : palette.inkPrimary)
                        .multilineTextAlignment(.leading)
                        .overlay {
                            GeometryReader { geo in
                                FountainPenInkStrokeShape()
                                    .trim(from: 0.0, to: inkTrimProgress)
                                    .stroke(
                                        LinearGradient(
                                            colors: [
                                                palette.inkPrimary.opacity(0.85),
                                                brassTint.opacity(0.92)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        ),
                                        style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
                                    )
                                    .frame(width: geo.size.width, height: geo.size.height)
                            }
                            .allowsHitTesting(false)
                        }

                    if task.isConditioning {
                        Text("Resets conditioning wear & moisture counters")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.accentLeather.opacity(isCompleted ? 0.65 : 0.92))
                    }
                }

                Spacer(minLength: 4)

                if isCompleted {
                    Text("SEALED")
                        .font(AtelierTypography.monoSmall)
                        .tracking(0.6)
                        .foregroundStyle(brassTint)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isCompleted ? brassTint.opacity(palette.isDark ? 0.10 : 0.07) : (isHovering ? palette.surfaceHover : palette.surfaceInset))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isCompleted ? brassTint.opacity(0.36) : palette.borderHairline,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .onChange(of: isCompleted) { _, completed in
            if completed {
                // 1. Fountain-pen nib sweeps across the task text with an ease-out flourish
                inkTrimProgress = 0.0
                withAnimation(.easeOut(duration: 0.38)) {
                    inkTrimProgress = 1.0
                }
                // 2. Embossed brass wax-seal stamps onto the page with spring settle
                sealScale = 1.82
                sealRotationDeg = -19.0
                sealOpacity = 0.25
                withAnimation(.spring(response: 0.34, dampingFraction: 0.56)) {
                    sealScale = 1.0
                    sealRotationDeg = -4.0
                    sealOpacity = 1.0
                }
            } else {
                withAnimation(.easeIn(duration: 0.18)) {
                    inkTrimProgress = 0.0
                    sealScale = 0.75
                    sealOpacity = 0.0
                }
            }
        }
    }
}

// MARK: - Organic Fountain-Pen Calligraphic Strikethrough Path

private struct FountainPenInkStrokeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 4 else { return path }

        let midY = rect.midY + 0.5
        let start = CGPoint(x: 0, y: midY + 1.3)
        let end = CGPoint(x: rect.width, y: midY - 0.8)
        let ctrl1 = CGPoint(x: rect.width * 0.34, y: midY - 1.8)
        let ctrl2 = CGPoint(x: rect.width * 0.74, y: midY + 1.1)

        path.move(to: start)
        path.addCurve(to: end, control1: ctrl1, control2: ctrl2)
        return path
    }
}

// MARK: - Embossed Brass Wax-Seal Medallion View

private struct EmbossedBrassWaxSealView: View {
    let isConditioning: Bool

    var body: some View {
        let highlightBrass = Color(.displayP3, red: 0.96, green: 0.87, blue: 0.61)
        let midBrass = Color(.displayP3, red: 0.79, green: 0.59, blue: 0.24)
        let deepBronze = Color(.displayP3, red: 0.45, green: 0.30, blue: 0.10)

        ZStack {
            BrassWaxSealRimShape(lobes: 12, lobeDepth: 0.10)
                .fill(
                    LinearGradient(
                        colors: [highlightBrass, midBrass, deepBronze],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.black.opacity(0.26), radius: 2.5, x: 0, y: 1.5)

            Circle()
                .strokeBorder(highlightBrass.opacity(0.75), lineWidth: 0.9)
                .padding(3.5)

            Image(systemName: isConditioning ? "drop.fill" : "checkmark")
                .font(.system(size: 9.5, weight: .black))
                .foregroundStyle(Color(.displayP3, red: 0.24, green: 0.15, blue: 0.04))
                .shadow(color: highlightBrass.opacity(0.55), radius: 0, x: 0, y: 0.6)
        }
    }
}

private struct BrassWaxSealRimShape: Shape {
    let lobes: Int
    let lobeDepth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let baseRadius = min(rect.width, rect.height) * 0.5 * (1.0 - lobeDepth)
        let amp = min(rect.width, rect.height) * 0.5 * lobeDepth
        let steps = max(48, lobes * 6)

        for step in 0...steps {
            let theta = (Double(step) / Double(steps)) * (.pi * 2.0)
            let wave = cos(theta * Double(lobes))
            let r = baseRadius + amp * CGFloat(wave)
            let pt = CGPoint(
                x: center.x + r * CGFloat(cos(theta)),
                y: center.y + r * CGFloat(sin(theta))
            )
            if step == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}
