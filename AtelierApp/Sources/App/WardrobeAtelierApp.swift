import SwiftUI
import AppKit
import CoreSpotlight

@main
public struct WardrobeAtelierApp: App {
    @StateObject private var store = AtelierStore()

    public init() {
        AtelierFontRegistry.ensureRegistered()
    }

    public var body: some Scene {
        WindowGroup("Wardrobe Atelier") {
            RootAtelierSplitView(store: store)
                .preferredColorScheme(store.appearanceMode.preferredColorScheme)
                .frame(minWidth: 1020, minHeight: 680)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    store.handleSpotlightUserActivity(activity)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 880)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Garment or Footwear…") {
                    store.activeEditorMode = .create(presetStatus: nil)
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("New Incoming Shipment Order…") {
                    store.activeEditorMode = .create(presetStatus: .inTransit)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("Capture Photo or Scan Receipt from iPhone…") {
                    store.triggerGlobalContinuityCamera()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Divider()

                Button("Export Touch ID Signed Insurance Dossier (PDF/A)…") {
                    Task { @MainActor in
                        await store.exportTouchIdSignedInsuranceDossier(ownerDisplayName: "")
                    }
                }

                Button("Vault, Backup & Intelligence…") {
                    store.isVaultSheetPresented = true
                }
                .keyboardShortcut("i", modifiers: [.command])
            }

            CommandMenu("Atelier") {
                Button("Search Wardrobe, Houses & Mills…") {
                    store.focusClosetSearch()
                }
                .keyboardShortcut("k", modifiers: [.command])

                Button("Find in Wardrobe…") {
                    store.focusClosetSearch()
                }
                .keyboardShortcut("f", modifiers: [.command])

                Button(store.isDiscreetMode ? "Show Valuations & Prices" : "Discreet Mode (Mask Valuations)") {
                    store.isDiscreetMode.toggle()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("Wardrobe") {
                    store.closeInspectionDrawer()
                    store.activeSection = .closet
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("Journeys & Dispatches") {
                    store.closeInspectionDrawer()
                    store.activeSection = .shipments
                }
                .keyboardShortcut("2", modifiers: [.command])

                Button("Fit & Tailor") {
                    store.closeInspectionDrawer()
                    store.activeSection = .sizing
                }
                .keyboardShortcut("3", modifiers: [.command])

                Button("Houses, Mills & Archive") {
                    store.closeInspectionDrawer()
                    store.activeSection = .analytics
                }
                .keyboardShortcut("4", modifiers: [.command])

                Button("Ensemble Cutting Table") {
                    store.closeInspectionDrawer()
                    store.activeSection = .lookbook
                }
                .keyboardShortcut("5", modifiers: [.command])

                Divider()

                Button("Previous Dossier Chapter") {
                    store.stepDossierChapter(-1)
                }
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button("Next Dossier Chapter") {
                    store.stepDossierChapter(1)
                }
                .keyboardShortcut(.rightArrow, modifiers: [])

                Divider()

                Button("Pop Out Tailor's Sizing Quick-Card") {
                    TearOffPanelController.shared.toggleSizingQuickCard(store: store)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Toggle Optical Weave & Stitching Loupe (Space)") {
                    TearOffPanelController.shared.toggleOpticalLoupe(store: store)
                }

                Button("Toggle Archive Time Scrubber") {
                    store.setTimeScrubber(enabled: !store.isTimeScrubbing)
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("Create APFS Vault Snapshot") {
                    store.createVaultSnapshot(label: "shortcut")
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Divider()

                Button("Close Dossier or Active Sheet") {
                    store.handleEscapeCommand()
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }

        MenuBarExtra("Wardrobe Atelier", systemImage: "hanger") {
            MenuBarAtelierView(store: store)
                .preferredColorScheme(store.appearanceMode.preferredColorScheme)
        }
        .menuBarExtraStyle(.window)

        Settings {
            AtelierMacSettingsSceneView(store: store)
                .preferredColorScheme(store.appearanceMode.preferredColorScheme)
        }
    }
}
