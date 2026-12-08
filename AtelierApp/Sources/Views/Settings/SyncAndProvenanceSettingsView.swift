import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Phase 4.2 Serverless P2P Sync & Phase 4.3 Touch ID Signed Insurance Dossier UI

public struct SyncAndProvenanceSettingsView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var ownerDisplayName: String = {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return full.isEmpty ? "Wardrobe Atelier Collector" : full
    }()
    @State private var peerTicketInput: String = ""
    @State private var e2eeKeyHexInput: String = ""
    @State private var isE2eeKeyDisclosureExpanded: Bool = false
    @State private var syncErrorMessage: String? = nil

    public init(store: AtelierStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            signedInsuranceDossierSection
            serverlessP2PSyncSection
        }
        .onAppear {
            store.refreshSyncStatus()
            if e2eeKeyHexInput.isEmpty,
               let loadedKey = try? TouchIdProvenanceEnclave.shared.loadOrCreateSyncEncryptionKeyHex() {
                e2eeKeyHexInput = loadedKey
            }
        }
    }

    // MARK: - 1. Touch ID Signed Archival Insurance Dossier (PDF/A)

    private var signedInsuranceDossierSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("TOUCH ID SIGNED ARCHIVAL INSURANCE DOSSIER (PDF/A)")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                if let pubKey = TouchIdProvenanceEnclave.shared.existingSignerPublicKeyHex() {
                    Text("Ed25519 Key: \(pubKey.prefix(10))…")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.statusEmerald)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.accentLeather.opacity(0.14))
                            .frame(width: 38, height: 38)
                        Image(systemName: "doc.badge.gearshape.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.accentLeather)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cryptographic Valuation & Provenance Dossier")
                            .font(AtelierTypography.bodySemibold)
                            .foregroundStyle(palette.inkPrimary)
                        Text("Compiles an archival PDF/A valuation ledger with multi-currency landed costs, high-resolution garment thumbnails, per-piece BLAKE3 hashes, and a Touch ID Ed25519 signature over the collection Merkle root in < 150ms.")
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    Text("Policyholder / Collector:")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkSecondary)

                    TextField("Collector full name for PDF/A title block", text: $ownerDisplayName)
                        .textFieldStyle(.plain)
                        .font(AtelierTypography.body)
                        .foregroundStyle(palette.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Button {
                        Task { @MainActor in
                            await store.exportTouchIdSignedInsuranceDossier(ownerDisplayName: ownerDisplayName)
                        }
                    } label: {
                        HStack(spacing: 7) {
                            if store.isExportingDossier {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "touchid")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text("Export Touch ID Signed Insurance Dossier (PDF/A)…")
                                .font(AtelierTypography.bodySemibold)
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(palette.accentLeather)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isExportingDossier)

                    Spacer()
                }

                if let report = store.lastDossierExportReport {
                    dossierExportReceiptCard(report)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    private func dossierExportReceiptCard(_ report: DossierExportResult) -> some View {
        let isFast = report.compileDurationMs < 150
        let fileURL = URL(fileURLWithPath: report.outputPdfPath)

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.statusEmerald)
                    Text("Signed PDF/A Dossier Compiled (\(report.itemCount) pieces)")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.inkPrimary)
                }

                Spacer()

                Text("\(report.compileDurationMs) ms\(isFast ? " (< 150ms)" : "")")
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(isFast ? palette.statusEmerald : palette.accentNavy)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill((isFast ? palette.statusEmerald : palette.accentNavy).opacity(0.14)))
            }

            if !report.merkleRootBlake3.isEmpty {
                HStack(spacing: 6) {
                    Text("Merkle Root:")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Text(report.merkleRootBlake3)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            if !report.pdfBlake3Hash.isEmpty {
                HStack(spacing: 6) {
                    Text("PDF BLAKE3:")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                    Text(report.pdfBlake3Hash)
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            HStack(spacing: 10) {
                Button {
                    NSWorkspace.shared.open(fileURL)
                } label: {
                    Label("Open PDF/A", systemImage: "doc.richtext")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.inkSecondary)
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceElevated))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.statusEmerald.opacity(0.38), lineWidth: 1))
    }

    // MARK: - 2. Serverless P2P Sync (`Iroh QUIC + Loro CRDT + XChaCha20-Poly1305 E2EE`)

    private var serverlessP2PSyncSection: some View {
        let status = store.syncStatus

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SERVERLESS P2P SYNC (IROH QUIC · LORO CRDT · E2EE)")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.6)
                    .foregroundStyle(palette.inkSecondary)

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(status?.syncEnabled == true ? palette.statusEmerald : palette.inkTertiary)
                        .frame(width: 6.5, height: 6.5)
                    Text(status?.syncEnabled == true ? "P2P Synced" : "Zero Background Sockets")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(status?.syncEnabled == true ? palette.statusEmerald : palette.inkSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                // Live SyncStatusSnapshot Telemetry Bar
                HStack(spacing: 12) {
                    syncTelemetryBadge(
                        label: "Paired Macs",
                        value: "\(status?.pairedPeers ?? 0)"
                    )
                    syncTelemetryBadge(
                        label: "CRDT Ops",
                        value: "\(status?.crdtOpCount ?? 0)"
                    )
                    syncTelemetryBadge(
                        label: "Last Synced",
                        value: status?.lastSyncedAtMs.map { AtelierStore.formattedTodayLabel(from: $0) } ?? "Offline"
                    )
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accentNavy)
                        .padding(.top, 1)
                    Text("Air-Gapped By Default: Zero background network listeners run unless you explicitly generate a 5-minute pairing ticket or sync with a peer ticket below. All CRDT state & BLAKE3 blobs are encrypted end-to-end with 256-bit XChaCha20-Poly1305.")
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(palette.borderHairline)

                // Ephemeral Pairing QR Generator
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("1. Host Ephemeral Pairing Ticket")
                                .font(AtelierTypography.bodySemibold)
                                .foregroundStyle(palette.inkPrimary)
                            Text("Generate a single-session QR code & ticket string to pair another Mac on your network.")
                                .font(AtelierTypography.caption)
                                .foregroundStyle(palette.inkSecondary)
                        }

                        Spacer()

                        Button {
                            syncErrorMessage = nil
                            do {
                                _ = try store.generateEphemeralPairingTicket(
                                    overrideEncryptionKeyHex: isE2eeKeyDisclosureExpanded ? e2eeKeyHexInput : nil
                                )
                            } catch {
                                syncErrorMessage = error.localizedDescription
                            }
                        } label: {
                            Label("Generate Ephemeral Pairing QR", systemImage: "qrcode")
                                .font(AtelierTypography.captionMedium)
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentNavy))
                        }
                        .buttonStyle(.plain)
                    }

                    if let ticket = store.activePairingTicket {
                        ephemeralQrTicketCard(ticket)
                    }
                }

                Divider().overlay(palette.borderHairline)

                // Pair with Peer Mac Ticket Input
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("2. Pair & Sync with Peer Mac")
                            .font(AtelierTypography.bodySemibold)
                            .foregroundStyle(palette.inkPrimary)

                        Spacer()

                        Button {
                            if let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
                                peerTicketInput = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Label("Paste Ticket", systemImage: "doc.on.clipboard")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.accentNavy)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        TextField("Paste peer Mac's ephemeral pairing ticket (atelier-p2p://…)", text: $peerTicketInput)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.monoSmall)
                            .foregroundStyle(palette.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.borderHairline, lineWidth: 1))

                        Button {
                            runPeerTicketSync()
                        } label: {
                            HStack(spacing: 6) {
                                if store.isSyncSessionActive {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                Text("Pair & Sync")
                                    .font(AtelierTypography.captionMedium)
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentLeather))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSyncSessionActive || peerTicketInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    // Keychain 256-bit XChaCha20-Poly1305 Key Disclosure
                    DisclosureGroup(isExpanded: $isE2eeKeyDisclosureExpanded) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Stored in macOS Keychain under service com.wardrobeatelier.app.sync (64-char hex / 32 bytes). Copy or paste to share a common E2EE vault key across Macs.")
                                .font(AtelierTypography.microBadge)
                                .foregroundStyle(palette.inkTertiary)

                            HStack(spacing: 8) {
                                TextField("64-character hex XChaCha20-Poly1305 key", text: $e2eeKeyHexInput)
                                    .textFieldStyle(.plain)
                                    .font(AtelierTypography.monoSmall)
                                    .foregroundStyle(palette.inkPrimary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceElevated))
                                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.borderHairline, lineWidth: 1))

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(e2eeKeyHexInput, forType: .string)
                                    store.presentToast("Copied 256-bit E2EE sync key")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.inkSecondary)
                                        .padding(6)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(palette.surfaceElevated))
                                }
                                .buttonStyle(.plain)
                                .help("Copy 64-char hex E2EE sync key")
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        Text("Keychain E2EE Vault Key (256-bit XChaCha20-Poly1305)")
                            .font(AtelierTypography.microBadge)
                            .foregroundStyle(palette.inkSecondary)
                    }
                }

                if let err = syncErrorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(palette.dangerCrimson)
                        Text(err)
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.dangerCrimson)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 11).fill(palette.surfaceInset))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(palette.borderHairline, lineWidth: 1))
        }
    }

    private func syncTelemetryBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(AtelierTypography.microBadge)
                .foregroundStyle(palette.inkSecondary)
            Text(value)
                .font(AtelierTypography.ledgerNumber)
                .foregroundStyle(palette.inkPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(palette.surfaceElevated))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.borderHairline, lineWidth: 1))
    }

    private func ephemeralQrTicketCard(_ ticket: SyncPairingTicket) -> some View {
        let qrImage = Self.generateCrispQrCodeImage(from: ticket.ticketQrPayload)
        let expiryDate = Date(timeIntervalSince1970: TimeInterval(ticket.expiresAtMs) / 1000.0)
        let timeFormatter: DateFormatter = {
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = .none
            return f
        }()

        return HStack(alignment: .center, spacing: 14) {
            if let qrImage {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 124, height: 124)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.borderStrong, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Endpoint: \(ticket.endpointId.prefix(18))")
                        .font(AtelierTypography.monoSmall)
                        .foregroundStyle(palette.inkPrimary)
                    Spacer()
                    Text("Expires \(timeFormatter.string(from: expiryDate))")
                        .font(AtelierTypography.microBadge)
                        .foregroundStyle(palette.accentLeather)
                }

                Text(ticket.ticketQrPayload)
                    .font(AtelierTypography.monoSmall)
                    .foregroundStyle(palette.inkSecondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(palette.surfaceInset))

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ticket.ticketQrPayload, forType: .string)
                    store.presentToast("Copied ephemeral P2P pairing ticket")
                } label: {
                    Label("Copy Pairing Ticket to Clipboard", systemImage: "doc.on.doc")
                        .font(AtelierTypography.captionMedium)
                        .foregroundStyle(palette.accentNavy)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceElevated))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(palette.accentNavy.opacity(0.35), lineWidth: 1))
    }

    private func runPeerTicketSync() {
        syncErrorMessage = nil
        let payload = peerTicketInput
        let keyOverride = isE2eeKeyDisclosureExpanded ? e2eeKeyHexInput : nil

        Task { @MainActor in
            do {
                _ = try await store.pairAndSyncWithPeer(
                    ticketPayload: payload,
                    overrideEncryptionKeyHex: keyOverride
                )
                peerTicketInput = ""
            } catch {
                syncErrorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Pure CoreImage `CIQRCodeGenerator` Rasterizer (Zero UIKit, Razor-Sharp Pixels)

    public static func generateCrispQrCodeImage(from payload: String) -> NSImage? {
        guard !payload.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"

        guard let outputCI = filter.outputImage else { return nil }
        let scaledCI = outputCI.transformed(by: CGAffineTransform(scaleX: 8.0, y: 8.0))
        let ciContext = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = ciContext.createCGImage(scaledCI, from: scaledCI.extent) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
