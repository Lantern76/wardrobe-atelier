import SwiftUI
import AppKit
import UniformTypeIdentifiers
#if canImport(AtelierCore)
import AtelierCore
#endif

public enum VaultSettingsTab: String, CaseIterable, Identifiable {
    case vaultAndBackups = "vault"
    case syncAndDossier = "sync"
    case intelligence = "intelligence"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .vaultAndBackups: return "Archive & Backups"
        case .syncAndDossier: return "Paired Sync & Dossier"
        case .intelligence: return "Visual Extensions"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .vaultAndBackups: return "archivebox"
        case .syncAndDossier: return "qrcode.viewfinder"
        case .intelligence: return "viewfinder"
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
                Rectangle().fill(palette.goldHairline).frame(height: 0.75)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if !isEmbeddedInSettingsScene && selectedTab == .intelligence {
                        IntelligenceSettingsView()
                    } else if !isEmbeddedInSettingsScene && selectedTab == .syncAndDossier {
                        SyncAndProvenanceSettingsView(store: store)
                    } else {
                        appearanceAndPrivacySection
                        localVaultAndSnapshotsSection
                        exportBackupsSection
                        if !isEmbeddedInSettingsScene {
                            SyncAndProvenanceSettingsView(store: store)
                        }
                        importAndPasteSection
                        demoAndDangerZoneSection
                    }
                }
                .padding(24)
            }

            if !isEmbeddedInSettingsScene {
                Rectangle().fill(palette.borderHairline).frame(height: 1)

                HStack {
                    Text("Private Local Archive · Zero Cloud Accounts or Telemetry")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkTertiary)
                    Spacer()
                    Button("Done") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.canvas)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 13)
            }
        }
        .frame(
            minWidth: isEmbeddedInSettingsScene ? 580 : 660,
            idealWidth: 660,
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

    // MARK: - Header

    private var sheetHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("WARDROBE ATELIER · ARCHIVE SETTINGS")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.4)
                        .foregroundStyle(palette.accentGold)
                    Text("Appearance, Backups & Private Storage")
                        .font(AtelierTypography.monographTitle)
                        .foregroundStyle(palette.inkPrimary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 22) {
                ForEach(VaultSettingsTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedTab = tab
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Text(tab.title.uppercased())
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(active ? palette.inkPrimary : palette.inkSecondary)
                            Rectangle()
                                .fill(active ? palette.accentGold : Color.clear)
                                .frame(height: 1.5)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    // MARK: - Appearance, Discreet Mode & Destination City

    private var appearanceAndPrivacySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("APPEARANCE, DISCREET VALUATIONS & HOME DESTINATION")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.2)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 8) {
                ForEach(AtelierAppearanceMode.allCases) { mode in
                    let isSelected = store.appearanceMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            store.appearanceMode = mode
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isSelected ? palette.accentGold : palette.inkSecondary)
                            Text(mode.displayName)
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(palette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(isSelected ? palette.accentGold.opacity(0.11) : palette.surfaceInset)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(isSelected ? palette.accentGold : palette.borderHairline, lineWidth: isSelected ? 1.0 : 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 16) {
                Toggle(isOn: $store.isDiscreetMode) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Discreet Mode (⌘⇧D)")
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Masks purchase prices and total archive valuation when sharing your screen.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                }
                .toggleStyle(.switch)

                Spacer()

                VStack(alignment: .leading, spacing: 3) {
                    Text("HOME DESTINATION")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(palette.inkTertiary)
                    TextField("New Orleans, LA", text: $store.destinationCityLabel)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .frame(width: 170)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
        }
    }

    // MARK: - Local Vault Location, Finder Reveal & APFS Snapshot

    private var localVaultAndSnapshotsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LOCAL STORAGE & INSTANT SNAPSHOTS")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.2)
                .foregroundStyle(palette.inkSecondary)

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Wardrobe Archive Directory")
                        .font(AtelierTypography.bodyMedium)
                        .foregroundStyle(palette.inkPrimary)
                    Text(store.vaultRootURL.path)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                        .textSelection(.enabled)
                }

                HStack(spacing: 10) {
                    Button {
                        store.revealVaultInFinder()
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderStrong, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.createVaultSnapshot(label: "manual")
                    } label: {
                        Label("Create Recovery Snapshot", systemImage: "clock.arrow.circlepath")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.canvas)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset.opacity(0.55)))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
        }
    }

    // MARK: - Archive, JSON & CSV Export

    private var exportBackupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("EXPORT PORTABLE ARCHIVES")
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(1.2)
                .foregroundStyle(palette.inkSecondary)

            HStack(spacing: 8) {
                Button {
                    runJsonBackupSavePanel(useAtelierExtension: true)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Archive (.atelier)")
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Full backup with macOS QuickLook preview")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.goldHairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)

                Button {
                    runJsonBackupSavePanel(useAtelierExtension: false)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Portable JSON (.json)")
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Structured folios, houses, mills & dossiers")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)

                Button {
                    runCsvExportSavePanel()
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Spreadsheet (.csv)")
                            .font(AtelierTypography.bodyMedium)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Numbers & Excel ledger table")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Import File or Paste Archive

    private var importAndPasteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("IMPORT ARCHIVE, HTML DASHBOARD OR SPREADSHEET")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.2)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                Button {
                    isImportFilePickerPresented = true
                } label: {
                    Label("Select .atelier, .html, .json or .csv…", systemImage: "doc.badge.plus")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentGold)
                }
                .buttonStyle(.plain)
            }

            TextEditor(text: $rawImportText)
                .font(AtelierTypography.folioIndex)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 82)
                .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderHairline, lineWidth: 0.75))

            HStack {
                Text("Imports .atelier backups, standalone .html dashboards (preserving embedded photographs), .json, or .csv rows.")
                    .font(AtelierTypography.caption)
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
                    Text("Import Text")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 3).fill(palette.inkPrimary))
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
                Label("Load Sample Archive", systemImage: "archivebox")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.surfaceInset))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(palette.borderStrong, lineWidth: 0.75))
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                store.clearEntireWardrobe()
                if !isEmbeddedInSettingsScene {
                    dismiss()
                }
            } label: {
                Label("Clear Entire Archive", systemImage: "trash")
                    .font(AtelierTypography.captionMedium)
                    .foregroundStyle(palette.dangerCrimson)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 3).fill(palette.dangerCrimson.opacity(0.09)))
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
