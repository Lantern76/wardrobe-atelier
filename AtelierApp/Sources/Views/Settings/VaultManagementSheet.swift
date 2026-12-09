import SwiftUI
import AppKit
import UniformTypeIdentifiers

public enum VaultSettingsTab: String, CaseIterable, Identifiable {
    case vaultAndBackups = "vault"
    case syncAndDossier = "sync"
    case intelligence = "intelligence"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .vaultAndBackups: return "Vault & Backups"
        case .syncAndDossier: return "P2P Sync & Dossier"
        case .intelligence: return "On-Device Intelligence"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .vaultAndBackups: return "externaldrive.badge.checkmark"
        case .syncAndDossier: return "qrcode.viewfinder"
        case .intelligence: return "cpu"
        }
    }
}

public struct VaultManagementSheet: View {
    @ObservedObject public var store: AtelierStore
    public let isEmbeddedInSettingsScene: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.atelierPalette) private var palette

    @State private var selectedTab: VaultSettingsTab = .vaultAndBackups
    @State private var rawImportText: String = ""
    @State private var isImportFilePickerPresented: Bool = false

    public init(store: AtelierStore, isEmbeddedInSettingsScene: Bool = false) {
        self.store = store
        self.isEmbeddedInSettingsScene = isEmbeddedInSettingsScene
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !isEmbeddedInSettingsScene {
                sheetHeader
                Divider().overlay { palette.borderHairline }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !isEmbeddedInSettingsScene && selectedTab == .intelligence {
                        IntelligenceSettingsView()
                    } else if !isEmbeddedInSettingsScene && selectedTab == .syncAndDossier {
                        SyncAndProvenanceSettingsView(store: store)
                    } else {
                        appearanceThemeSection
                        localVaultAndSnapshotsSection
                        exportBackupsSection
                        if !isEmbeddedInSettingsScene {
                            SyncAndProvenanceSettingsView(store: store)
                        }
                        importAndPasteSection
                        demoAndDangerZoneSection
                    }
                }
                .padding(22)
            }

            if !isEmbeddedInSettingsScene {
                Divider().overlay { palette.borderHairline }

                HStack {
                    Text("100% Offline Local Vault · Zero Telemetry · Content-Addressed BLAKE3")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkTertiary)
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.bodySemibold)
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.inkPrimary))
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
            }
        }
        .frame(
            minWidth: isEmbeddedInSettingsScene ? 580 : 650,
            idealWidth: 650,
            minHeight: isEmbeddedInSettingsScene ? 520 : 690,
            idealHeight: 690
        )
        .background(palette.surfaceElevated)
        .fileImporter(
            isPresented: $isImportFilePickerPresented,
            allowedContentTypes: Self.supportedImportContentTypes,
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let didScope = url.startAccessingSecurityScopedResource()
                defer { if didScope { url.stopAccessingSecurityScopedResource() } }
                let content = (try? String(contentsOf: url, encoding: .utf8))
                    ?? (try? String(contentsOf: url, encoding: .isoLatin1))
                if let content {
                    if store.importRawPayload(content), !isEmbeddedInSettingsScene {
                        dismiss()
                    }
                } else {
                    store.presentToast("Could not read selected file as text")
                }
            }
        }
    }

    // MARK: - Header with Segmented Vault / Intelligence Switcher

    private var sheetHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local Vault, Backups & On-Device Intelligence")
                        .font(AtelierTypography.editorialTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text("Manage APFS snapshots, portable backups, Display-P3 themes, and opt-in CoreML model packs.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(VaultSettingsTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.sfSymbol)
                                .font(.system(size: 12, weight: .semibold))
                            Text(tab.title)
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(active ? palette.canvas : palette.inkSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? palette.inkPrimary : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    // MARK: - Theme Switcher (Archival Linen / Candlelit Atelier)

    private var appearanceThemeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CALIBRATED DISPLAY-P3 APPEARANCE")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 10) {
                ForEach(AtelierAppearanceMode.allCases) { mode in
                    let isSelected = store.appearanceMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            store.appearanceMode = mode
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(isSelected ? palette.accentLeather : palette.inkSecondary)
                            Text(mode.displayName)
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? palette.accentLeather.opacity(0.12) : palette.surfaceInset)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? palette.accentLeather : palette.borderHairline, lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Local Vault Location, Finder Reveal & APFS Snapshot

    private var localVaultAndSnapshotsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MACOS LOCAL VAULT & APFS SNAPSHOTS")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.fill.badge.checkmark")
                        .font(.system(size: 18))
                        .foregroundStyle(palette.accentLeather)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Content-Addressed Multimodal Vault")
                            .font(AtelierTypography.bodySemibold)
                            .foregroundStyle(palette.inkPrimary)
                        Text(store.vaultRootURL.path)
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.inkSecondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button {
                        store.revealVaultInFinder()
                    } label: {
                        Label("Reveal Vault in Finder", systemImage: "folder")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.createVaultSnapshot(label: "manual")
                    } label: {
                        Label("Create Instant APFS Snapshot", systemImage: "clock.badge.checkmark")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    // MARK: - JSON & CSV Export

    private var exportBackupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("EXPORT PORTABLE BACKUPS & SIGNED DOSSIER")
                .font(AtelierTypography.sectionEyebrow)
                .tracking(0.6)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 10) {
                Button {
                    runJsonBackupSavePanel(useAtelierExtension: true)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.and.arrow.backward.fill")
                            .foregroundStyle(palette.accentLeather)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Export Archive (.atelier)")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("QuickLook-enabled full vault backup")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.inkSecondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    runJsonBackupSavePanel(useAtelierExtension: false)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.doc.fill")
                            .foregroundStyle(palette.accentLeather)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Export Backup (.json)")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("Portable JSON items, sizes & outfits")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.inkSecondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    runCsvExportSavePanel()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tablecells")
                            .foregroundStyle(palette.accentNavy)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Spreadsheet (.csv)")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("RFC-4180 Numbers / Excel")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.inkSecondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Import File or Paste Archive / HTML Dashboard / JSON / CSV

    private var importAndPasteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("IMPORT BACKUP, STANDALONE .HTML DASHBOARD OR CSV")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button {
                    isImportFilePickerPresented = true
                } label: {
                    Label("Choose .atelier, .html, .json or .csv…", systemImage: "doc.badge.plus")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)
                .help("Import a .atelier archive, standalone Wardrobe Atelier .html dashboard (preserving embedded photos), .json backup, or .csv spreadsheet.")
            }

            TextEditor(text: $rawImportText)
                .font(AtelierTypography.monoSmall)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 86)
                .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))

            HStack {
                Text("Supports .atelier archives, v1.0/v2.0 .json backups, standalone .html dashboards (preserving embedded photos), or .csv rows.")
                    .font(AtelierTypography.microBadge)
                    .foregroundStyle(palette.inkTertiary)
                Spacer()
                Button {
                    if store.importRawPayload(rawImportText) {
                        rawImportText = ""
                        if !isEmbeddedInSettingsScene {
                            dismiss()
                        }
                    }
                } label: {
                    Text("Run Paste Import")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 7).fill(palette.accentLeather))
                }
                .buttonStyle(.plain)
                .disabled(rawImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: - Sample Closet & Vault Reset

    private var demoAndDangerZoneSection: some View {
        HStack {
            Button {
                store.loadSampleDemoCloset()
                if !isEmbeddedInSettingsScene {
                    dismiss()
                }
            } label: {
                Label("Load Sample Demo Closet", systemImage: "sparkles")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderStrong, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                store.clearEntireWardrobe()
                if !isEmbeddedInSettingsScene {
                    dismiss()
                }
            } label: {
                Label("Clear Entire Wardrobe", systemImage: "trash")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.dangerCrimson)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.dangerCrimson.opacity(0.10)))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Native AppKit Save Panels

    private func runJsonBackupSavePanel(useAtelierExtension: Bool = false) {
        let panel = NSSavePanel()
        panel.title = useAtelierExtension
            ? "Export Wardrobe Atelier Archive (.atelier)"
            : "Export Wardrobe Atelier JSON Backup"
        let ext = useAtelierExtension ? "atelier" : "json"
        panel.nameFieldStringValue = "wardrobe_atelier_backup_\(Self.isoDateStamp()).\(ext)"
        if useAtelierExtension, let atelierType = UTType("com.wardrobeatelier.backup") ?? UTType(filenameExtension: "atelier") {
            panel.allowedContentTypes = [atelierType, .json]
        } else {
            panel.allowedContentTypes = [.json]
        }
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            store.exportJsonBackup(to: url)
        }
    }

    private func runCsvExportSavePanel() {
        let panel = NSSavePanel()
        panel.title = "Export Wardrobe Atelier CSV Spreadsheet"
        panel.nameFieldStringValue = "wardrobe_atelier_items_\(Self.isoDateStamp()).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.buildCsvExportPayload().write(to: url, atomically: true, encoding: .utf8)
                store.presentToast("Exported wardrobe spreadsheet (.csv)")
            } catch {
                store.presentToast("CSV export failed: \(error.localizedDescription)")
            }
        }
    }

    private static var supportedImportContentTypes: [UTType] {
        var types: [UTType] = [.json, .html, .commaSeparatedText, .plainText]
        if let atelierUTI = UTType("com.wardrobeatelier.backup") {
            types.insert(atelierUTI, at: 0)
        } else if let atelierExt = UTType(filenameExtension: "atelier") {
            types.insert(atelierExt, at: 0)
        }
        return types
    }

    private static func isoDateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
