import CryptoKit
import Foundation
import XCTest
#if canImport(AtelierCore)
import AtelierCore
#endif

final class Phase4SyncAndProvenanceTests: XCTestCase {
    private var tempWorkspaceURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = FileManager.default.temporaryDirectory
        tempWorkspaceURL = base.appendingPathComponent(
            "WardrobeAtelierPhase4Tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: tempWorkspaceURL,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let tempWorkspaceURL, FileManager.default.fileExists(atPath: tempWorkspaceURL.path) {
            try? FileManager.default.removeItem(at: tempWorkspaceURL)
        }
        tempWorkspaceURL = nil
        try super.tearDownWithError()
    }

    // MARK: - Cryptographic BLAKE3 Merkle Provenance, Ed25519 Verification & Typst PDF Dossier

    func testMerkleProvenanceEd25519VerificationAndTypstInsuranceDossierExport() throws {
        let vaultRootURL = tempWorkspaceURL.appendingPathComponent("vault", isDirectory: true)
        let engine = try AtelierVaultEngine.open(vaultRootDir: vaultRootURL.path)

        let seededCount = try engine.seedDemoClosetIfEmpty()
        XCTAssertGreaterThan(seededCount, 0, "Expected empty vault to seed demo heritage garments")

        let items = try engine.listItems()
        let firstItem = try XCTUnwrap(items.first, "Expected at least one seeded garment in vault")

        // 1. Retrieve unsigned 64-character BLAKE3 Merkle root for the garment & its event log
        let unsignedProof = try engine.computeItemProvenance(
            itemId: firstItem.id,
            signerPubHex: nil,
            signatureHex: nil
        )
        XCTAssertEqual(unsignedProof.itemId, firstItem.id)
        XCTAssertEqual(unsignedProof.merkleRootBlake3.count, 64)
        XCTAssertFalse(unsignedProof.leafHashes.isEmpty)
        XCTAssertFalse(unsignedProof.verified)

        // 2. Decode merkleRootBlake3 into 32 raw bytes & sign with CryptoKit Curve25519 (Ed25519)
        let merkleRootBytes = try decodeHex(unsignedProof.merkleRootBlake3)
        XCTAssertEqual(merkleRootBytes.count, 32, "Decoded BLAKE3 Merkle root must be 32 raw bytes")

        let privateKey = Curve25519.Signing.PrivateKey()
        let signatureData = try privateKey.signature(for: merkleRootBytes)
        let pubHex = hexEncode(privateKey.publicKey.rawRepresentation)
        let sigHex = hexEncode(signatureData)

        XCTAssertEqual(pubHex.count, 64)
        XCTAssertEqual(sigHex.count, 128)

        let signedProof = try engine.computeItemProvenance(
            itemId: firstItem.id,
            signerPubHex: pubHex,
            signatureHex: sigHex
        )
        XCTAssertEqual(signedProof.itemId, firstItem.id)
        XCTAssertEqual(signedProof.merkleRootBlake3, unsignedProof.merkleRootBlake3)
        XCTAssertTrue(
            signedProof.verified,
            "Expected Rust ed25519-dalek verifier to validate CryptoKit Curve25519 signature over 32-byte Merkle root"
        )

        // 3. Export embedded Typst Insurance & Provenance PDF Dossier (< 500ms budget)
        let pdfURL = tempWorkspaceURL.appendingPathComponent("WardrobeAtelier-Insurance-Dossier.pdf")
        let dossier = try engine.exportInsuranceDossier(
            outputPdfPath: pdfURL.path,
            ownerDisplayName: "Atelier Collector",
            signerPubHex: pubHex,
            signatureHex: sigHex
        )

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: pdfURL.path),
            "Expected compiled Typst insurance dossier PDF on disk at \(pdfURL.path)"
        )
        let pdfBytes = try Data(contentsOf: pdfURL)
        XCTAssertTrue(
            pdfBytes.starts(with: Data("%PDF-".utf8)),
            "Expected exported dossier file to begin with %PDF- header"
        )
        XCTAssertEqual(
            dossier.pdfBlake3Hash.count,
            64,
            "Expected non-empty 64-character BLAKE3 digest for exported PDF"
        )
        XCTAssertGreaterThan(dossier.itemCount, 0)
        XCTAssertLessThan(
            dossier.compileDurationMs,
            500,
            "Expected embedded Typst PDF dossier compilation in < 500ms, measured \(dossier.compileDurationMs)ms"
        )
    }

    // MARK: - Opt-In Zero-Cloud P2P Sync Guardrail & Pairing Ticket Generation

    func testOptInSyncDisabledByDefaultAndPairingTicketGeneration() throws {
        let vaultRootURL = tempWorkspaceURL.appendingPathComponent("sync-vault", isDirectory: true)
        let engine = try AtelierVaultEngine.open(vaultRootDir: vaultRootURL.path)

        // 0 unprompted network calls: sync must default to disabled on vault open
        let status = engine.getSyncStatus()
        XCTAssertFalse(
            status.syncEnabled,
            "Expected P2P sync to be disabled by default (zero unprompted network calls)"
        )
        XCTAssertEqual(status.pairedPeers, 0)

        let keyHex = String(repeating: "a1", count: 32)
        XCTAssertEqual(keyHex.count, 64)

        let ticket = try engine.generateSyncPairingTicket(encryptionKeyHex: keyHex)
        XCTAssertFalse(ticket.endpointId.isEmpty)
        XCTAssertFalse(
            ticket.ticketQrPayload.isEmpty,
            "Expected non-empty pairing ticket QR payload"
        )
        XCTAssertGreaterThan(ticket.expiresAtMs, ticket.createdAtMs)
    }

    // MARK: - Hex Helpers

    private func hexEncode(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private func decodeHex(_ hex: String) throws -> Data {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count.isMultiple(of: 2) else {
            throw NSError(
                domain: "Phase4SyncAndProvenanceTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Hex string must have an even character count"]
            )
        }
        var bytes = Data(capacity: clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let nextIndex = clean.index(index, offsetBy: 2)
            let pair = clean[index..<nextIndex]
            guard let byte = UInt8(pair, radix: 16) else {
                throw NSError(
                    domain: "Phase4SyncAndProvenanceTests",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Invalid hex byte '\(pair)'"]
                )
            }
            bytes.append(byte)
            index = nextIndex
        }
        return bytes
    }
}
