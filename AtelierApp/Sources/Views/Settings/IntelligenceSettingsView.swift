import SwiftUI
import AppKit

// MARK: - Native macOS Settings Scene Container (`⌘,`)

public struct AtelierMacSettingsSceneView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.colorScheme) private var systemColorScheme

    public init(store: AtelierStore) {
        self.store = store
    }

    private var resolvedPalette: AtelierPalette {
        AtelierPalette.resolve(for: systemColorScheme, mode: store.appearanceMode)
    }

    public var body: some View {
        let palette = resolvedPalette

        TabView {
            ScrollView {
                IntelligenceSettingsView()
                    .padding(22)
            }
            .tabItem {
                Label("On-Device Intelligence", systemImage: "cpu")
            }

            ScrollView {
                SyncAndProvenanceSettingsView(store: store)
                    .padding(22)
            }
            .tabItem {
                Label("P2P Sync & Dossier", systemImage: "qrcode.viewfinder")
            }

            VaultManagementSheet(store: store, isEmbeddedInSettingsScene: true)
                .tabItem {
                    Label("Vault & Backups", systemImage: "externaldrive.badge.checkmark")
                }
        }
        .frame(width: 700, height: 660)
        .background(palette.surfaceElevated)
        .environment(\.atelierPalette, palette)
    }
}

// MARK: - Tiered On-Device Intelligence & Opt-In Model Pack Manager View

public struct IntelligenceSettingsView: View {
    @ObservedObject private var packManager = ModelPackManager.shared
    @Environment(\.atelierPalette) private var palette
    @State private var importErrorAlertMessage: String? = nil

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            hardwareAndPrivacyHeader
            ForEach(packManager.descriptors) { descriptor in
                tierPackCard(descriptor)
            }
            if let err = importErrorAlertMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.dangerCrimson)
                    Text(err)
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Button("Dismiss") {
                        importErrorAlertMessage = nil
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkSecondary)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.dangerCrimson.opacity(0.12)))
            }
        }
    }

    // MARK: - Live Hardware Badge & Offline-First Guarantee

    private var hardwareAndPrivacyHeader: some View {
        let memGiB = packManager.physicalMemoryGiB
        let isAS = packManager.isAppleSilicon

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: isAS ? "cpu.fill" : "desktopcomputer")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accentNavy)
                    Text(isAS ? "Apple Silicon" : "Intel Mac")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(palette.accentNavy.opacity(0.12)))

                HStack(spacing: 6) {
                    Image(systemName: "memorychip")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.accentLeather)
                    Text("\(memGiB) GB Unified Memory")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(palette.accentLeather.opacity(0.12)))

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.statusEmerald)
                        .frame(width: 7, height: 7)
                    Text("Air-Gap Safe")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.statusEmerald)
                }
            }

            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(palette.statusEmerald)
                    .padding(.top, 1)

                Text("Strict Offline-First Guarantee: Zero network activity occurs unless you explicitly initiate a Model Pack download below. All inference runs 100% locally on your Mac, and packs can be deleted in 1 click or imported offline from disk.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - Individual Tier Pack Card

    private func tierPackCard(_ descriptor: ModelPackDescriptor) -> some View {
        let state = packManager.state(for: descriptor.id)
        let meetsHardware = packManager.meetsHardwareRecommendation(for: descriptor.id)
        let sizeBadgeText: String = descriptor.estimatedSizeBytes == 0
            ? "0 MB · Built-In"
            : "\(Self.formatBytes(descriptor.estimatedSizeBytes))"
        let tierEyebrow: String = {
            switch descriptor.id {
            case .tier0: return "TIER 0 · BUILT-IN MACOS FRAMEWORKS"
            case .tier1: return "TIER 1 · ESSENTIAL INTELLIGENCE PACK"
            case .tier2: return "TIER 2 · ATELIER STUDIO & ARCHIVIST PRO"
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tierEyebrow)
                        .font(AtelierTypography.sectionEyebrow)
                        .tracking(0.6)
                        .foregroundStyle(palette.accentLeather)

                    Text(descriptor.title)
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                HStack(spacing: 6) {
                    if descriptor.recommendedMinMemoryGiB >= 16 {
                        Text(meetsHardware ? "\(descriptor.recommendedMinMemoryGiB) GB+ Ready" : "\(descriptor.recommendedMinMemoryGiB) GB+ Recommended")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(meetsHardware ? palette.statusEmerald : palette.accentLeather)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule().fill((meetsHardware ? palette.statusEmerald : palette.accentLeather).opacity(0.14))
                            )
                    }

                    Text(sizeBadgeText)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(palette.surfaceElevated))
                        .overlay(Capsule().strokeBorder(palette.borderHairline, lineWidth: 1))
                }
            }

            Text(descriptor.subtitle)
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(descriptor.capabilities, id: \.self) { cap in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.accentNavy)
                        Text(cap)
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkPrimary)
                    }
                }
            }

            if !descriptor.expectedSha256Hex.isEmpty {
                Text("Expected SHA-256: \(descriptor.expectedSha256Hex.prefix(20))…")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkTertiary)
            }

            Divider().overlay { palette.borderHairline }

            installStateActionRow(for: descriptor.id, state: state)
        }
        .padding(15)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surfaceInset))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func installStateActionRow(for tier: IntelligenceTierId, state: ModelPackInstallState) -> some View {
        switch state {
        case .builtInActive:
            HStack {
                Label("Active on macOS 14+ (Zero Download Required)", systemImage: "checkmark.seal.fill")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.statusEmerald)
                Spacer()
            }

        case .notInstalled:
            HStack(spacing: 10) {
                Button {
                    packManager.startExplicitDownload(for: tier)
                } label: {
                    Label("Download Pack", systemImage: "arrow.down.circle.fill")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
                }
                .buttonStyle(.plain)

                Button {
                    chooseOfflinePackFolder(for: tier)
                } label: {
                    Label("Import Offline Pack Folder…", systemImage: "folder.badge.plus")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()
            }

        case .downloading(let progress, let downloadedBytes, let totalBytes):
            let clampedProgress = min(max(Double(progress), 0.0), 1.0)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(String(format: "Downloading Model Pack… %.0f%%", clampedProgress * 100.0))
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Text("\(Self.formatBytes(downloadedBytes)) / \(Self.formatBytes(totalBytes))")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkSecondary)

                    Button("Cancel") {
                        packManager.cancelDownload(for: tier)
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.dangerCrimson)
                    .padding(.leading, 6)
                }

                ProgressView(value: clampedProgress)
                    .tint(palette.accentNavy)
            }

        case .verifyingChecksum:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Verifying cryptographic SHA-256 manifest checksum…")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.accentNavy)
                Spacer()
            }

        case .installed(_, let diskBytes):
            HStack(spacing: 10) {
                Label("Installed Locally (\(Self.formatBytes(diskBytes)))", systemImage: "checkmark.circle.fill")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.statusEmerald)

                Spacer()

                Button {
                    chooseOfflinePackFolder(for: tier)
                } label: {
                    Text("Replace from Folder…")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    do {
                        try packManager.deleteInstalledPack(for: tier)
                    } catch {
                        importErrorAlertMessage = error.localizedDescription
                    }
                } label: {
                    Label("Delete Pack", systemImage: "trash")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.dangerCrimson)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(palette.dangerCrimson.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }

        case .failed(let reason):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.dangerCrimson)
                    Text(reason)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.dangerCrimson)
                        .lineLimit(2)
                }

                HStack(spacing: 10) {
                    Button {
                        packManager.startExplicitDownload(for: tier)
                    } label: {
                        Label("Retry Download", systemImage: "arrow.clockwise")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.accentNavy))
                    }
                    .buttonStyle(.plain)

                    Button {
                        chooseOfflinePackFolder(for: tier)
                    } label: {
                        Label("Import Offline Folder…", systemImage: "folder")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Air-Gapped Offline Folder Importer

    private func chooseOfflinePackFolder(for tier: IntelligenceTierId) {
        let panel = NSOpenPanel()
        panel.title = "Select Pre-Downloaded Wardrobe Atelier Model Pack Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let folderURL = panel.url {
            importErrorAlertMessage = nil
            do {
                try packManager.importOfflinePackFolder(from: folderURL, for: tier)
            } catch {
                importErrorAlertMessage = error.localizedDescription
            }
        }
    }

    private static func formatBytes<T: BinaryInteger>(_ bytes: T) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(0, Int64(clamping: bytes)))
    }
}
