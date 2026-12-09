import Foundation
import LocalAuthentication
import CryptoKit
import Security

// MARK: - Touch ID Biometric & Keychain Cryptographic Enclave

public enum TouchIdProvenanceError: LocalizedError, Sendable {
    case authenticationUnavailable(String)
    case cancelledByUser
    case authenticationFailed(String)
    case invalidEncryptionKeyHex
    case randomGenerationFailed(OSStatus)
    case signingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .authenticationUnavailable(let detail):
            return "Mac owner authentication is unavailable: \(detail)"
        case .cancelledByUser:
            return "Touch ID authentication was cancelled."
        case .authenticationFailed(let detail):
            return "Touch ID verification failed: \(detail)"
        case .invalidEncryptionKeyHex:
            return "Sync encryption key must be exactly 64 hexadecimal characters (256-bit XChaCha20-Poly1305 key)."
        case .randomGenerationFailed(let status):
            return "Secure random key generation failed (OSStatus \(status))."
        case .signingFailed(let detail):
            return "Ed25519 provenance signing failed: \(detail)"
        }
    }
}

/// Manages macOS Touch ID / Device Owner biometric gating (`LocalAuthentication.LAContext`),
/// a Keychain-persisted `CryptoKit.Curve25519.Signing.PrivateKey` (Ed25519) for signing BLAKE3 Merkle roots,
/// and a Keychain-persisted 256-bit (32-byte) `XChaCha20-Poly1305` E2EE peer sync key.
public final class TouchIdProvenanceEnclave: @unchecked Sendable {
    public static let shared = TouchIdProvenanceEnclave()

    public static let provenanceSigningService = "com.wardrobeatelier.app.provenance"
    public static let provenanceSigningAccount = "atelier-ed25519-signing-seed-v2"

    public static let syncEncryptionService = "com.wardrobeatelier.app.sync"
    public static let syncEncryptionAccount = "atelier-xchacha20-e2ee-key-v2"

    private let lock = NSLock()
    private var fallbackInMemorySigningSeed: Data?
    private var fallbackInMemorySyncKey: Data?

    private init() {}

    // MARK: - Biometric Authentication & Deterministic 32-Byte BLAKE3 Root Ed25519 Signing

    /// Prompts macOS Touch ID (`.deviceOwnerAuthenticationWithBiometrics`, falling back cleanly to
    /// `.deviceOwnerAuthentication` Mac passcode / Apple Watch if biometrics are unavailable or user selects fallback)
    /// and signs the cryptographic payload with the Keychain-persisted Ed25519 private key.
    ///
    /// - Important: **Deterministic Rust `ed25519-dalek` Interoperability Contract**:
    ///   When `payloadHex` is a valid even-length hex string (such as a 64-character BLAKE3 Merkle root),
    ///   this method decodes `payloadHex` into its raw 32-byte binary representation (`Data(hexString: payloadHex)`)
    ///   and signs those exact 32 bytes via `Curve25519.Signing.PrivateKey.signature(for:)`.
    ///   This guarantees deterministic verification against `ed25519_dalek::VerifyingKey::verify(&root_bytes_32, &sig)`
    ///   inside `atelier-core`. If `payloadHex` is non-hex text, it signs `Data(payloadHex.utf8)`.
    public func authenticateAndSignHexPayload(
        _ payloadHex: String,
        reason: String
    ) async throws -> (publicKeyHex: String, signatureHex: String) {
        try await evaluateDeviceOwnerAuthentication(reason: reason)
        return try signHexPayloadWithEnclaveKey(payloadHex)
    }

    /// Returns the 64-character lowercase hex Ed25519 public key if a provenance signing key has already been provisioned.
    public func existingSignerPublicKeyHex() -> String? {
        guard let rawSeed = readKeychainData(
            service: Self.provenanceSigningService,
            account: Self.provenanceSigningAccount
        ) ?? readFallbackSigningSeed(),
              rawSeed.count == 32,
              let privKey = try? Curve25519.Signing.PrivateKey(rawRepresentation: rawSeed) else {
            return nil
        }
        return privKey.publicKey.rawRepresentation.atelierHexLowerString
    }

    // MARK: - 256-Bit XChaCha20-Poly1305 Serverless P2P Sync Key (`com.wardrobeatelier.app.sync`)

    /// Loads or provisions a 32-byte cryptographically random `XChaCha20-Poly1305` E2EE sync key
    /// in the macOS Keychain under service `com.wardrobeatelier.app.sync`, returning its 64-char lowercase hex encoding.
    public func loadOrCreateSyncEncryptionKeyHex() throws -> String {
        lock.lock()
        defer { lock.unlock() }

        if let existing = readKeychainData(
            service: Self.syncEncryptionService,
            account: Self.syncEncryptionAccount
        ), existing.count == 32 {
            return existing.atelierHexLowerString
        }

        if let memKey = fallbackInMemorySyncKey, memKey.count == 32 {
            return memKey.atelierHexLowerString
        }

        var randomBytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        guard status == errSecSuccess else {
            throw TouchIdProvenanceError.randomGenerationFailed(status)
        }
        let generatedKey = Data(randomBytes)
        if !upsertKeychainData(
            generatedKey,
            service: Self.syncEncryptionService,
            account: Self.syncEncryptionAccount
        ) {
            fallbackInMemorySyncKey = generatedKey
        }
        return generatedKey.atelierHexLowerString
    }

    /// Updates the local Keychain E2EE sync key (`com.wardrobeatelier.app.sync`) with a peer-shared 64-char hex key.
    public func updateSyncEncryptionKeyHex(_ newKeyHex: String) throws {
        let trimmed = newKeyHex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 64, let keyData = Data(hexString: trimmed), keyData.count == 32 else {
            throw TouchIdProvenanceError.invalidEncryptionKeyHex
        }
        lock.lock()
        defer { lock.unlock() }

        fallbackInMemorySyncKey = keyData
        _ = upsertKeychainData(
            keyData,
            service: Self.syncEncryptionService,
            account: Self.syncEncryptionAccount
        )
    }

    // MARK: - InternalLAContext Policy Evaluation

    private func evaluateDeviceOwnerAuthentication(reason: String) async throws {
        let biometricContext = LAContext()
        biometricContext.localizedFallbackTitle = "Use Mac Passcode"

        var bioError: NSError?
        if biometricContext.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &bioError) {
            do {
                let granted = try await biometricContext.evaluatePolicy(
                    .deviceOwnerAuthenticationWithBiometrics,
                    localizedReason: reason
                )
                if granted { return }
            } catch let laErr as LAError {
                switch laErr.code {
                case .userCancel, .appCancel, .systemCancel:
                    throw TouchIdProvenanceError.cancelledByUser
                case .userFallback, .biometryNotAvailable, .biometryNotEnrolled, .biometryLockout:
                    // Proceed to Mac owner passcode / Apple Watch fallback policy below
                    break
                default:
                    throw TouchIdProvenanceError.authenticationFailed(laErr.localizedDescription)
                }
            } catch {
                throw TouchIdProvenanceError.authenticationFailed(error.localizedDescription)
            }
        }

        let ownerContext = LAContext()
        var ownerError: NSError?
        guard ownerContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &ownerError) else {
            let msg = ownerError?.localizedDescription ?? bioError?.localizedDescription ?? "No biometric or passcode policy configured on this Mac."
            throw TouchIdProvenanceError.authenticationUnavailable(msg)
        }

        do {
            let granted = try await ownerContext.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
            guard granted else {
                throw TouchIdProvenanceError.authenticationFailed("Owner authentication was not granted.")
            }
        } catch let laErr as LAError {
            if laErr.code == .userCancel || laErr.code == .appCancel || laErr.code == .systemCancel {
                throw TouchIdProvenanceError.cancelledByUser
            }
            throw TouchIdProvenanceError.authenticationFailed(laErr.localizedDescription)
        } catch {
            throw TouchIdProvenanceError.authenticationFailed(error.localizedDescription)
        }
    }

    // MARK: - Internal Ed25519 Key Provisioning & Signing

    private func signHexPayloadWithEnclaveKey(_ payloadHex: String) throws -> (publicKeyHex: String, signatureHex: String) {
        let privateKey = loadOrCreateSigningPrivateKey()
        let trimmed = payloadHex.trimmingCharacters(in: .whitespacesAndNewlines)

        // Decode 64-char BLAKE3 Merkle root hex into exact 32-byte Data for deterministic ed25519-dalek verification
        let messageBytes: Data
        if let decodedHex = Data(hexString: trimmed), !decodedHex.isEmpty {
            messageBytes = decodedHex
        } else {
            messageBytes = Data(trimmed.utf8)
        }

        do {
            let signature = try privateKey.signature(for: messageBytes)
            let pubHex = privateKey.publicKey.rawRepresentation.atelierHexLowerString
            let sigHex = signature.atelierHexLowerString
            return (publicKeyHex: pubHex, signatureHex: sigHex)
        } catch {
            throw TouchIdProvenanceError.signingFailed(error.localizedDescription)
        }
    }

    private func loadOrCreateSigningPrivateKey() -> Curve25519.Signing.PrivateKey {
        lock.lock()
        defer { lock.unlock() }

        if let existingSeed = readKeychainData(
            service: Self.provenanceSigningService,
            account: Self.provenanceSigningAccount
        ),
           existingSeed.count == 32,
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: existingSeed) {
            return key
        }

        if let memSeed = fallbackInMemorySigningSeed,
           memSeed.count == 32,
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: memSeed) {
            return key
        }

        let newKey = Curve25519.Signing.PrivateKey()
        let rawSeed = newKey.rawRepresentation
        if !upsertKeychainData(
            rawSeed,
            service: Self.provenanceSigningService,
            account: Self.provenanceSigningAccount
        ) {
            fallbackInMemorySigningSeed = rawSeed
        }
        return newKey
    }

    private func readFallbackSigningSeed() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return fallbackInMemorySigningSeed
    }

    // MARK: - macOS Login Keychain Helpers (Compatible with Ad-Hoc & Notarized Builds)

    private func readKeychainData(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return data
    }

    @discardableResult
    private func upsertKeychainData(_ data: Data, service: String, account: String) -> Bool {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        return addStatus == errSecSuccess
    }
}

// MARK: - Deterministic Hex <-> Data Conversion

public extension Data {
    /// Decodes a clean even-length hexadecimal string (e.g., 64-char BLAKE3 Merkle root -> 32-byte `Data`).
    init?(hexString: String) {
        var cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("0x") {
            cleaned.removeFirst(2)
        }
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else {
            return nil
        }

        var bytes = Data()
        bytes.reserveCapacity(cleaned.count / 2)

        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let nextIdx = cleaned.index(idx, offsetBy: 2)
            let pair = cleaned[idx..<nextIdx]
            guard let byte = UInt8(pair, radix: 16) else {
                return nil
            }
            bytes.append(byte)
            idx = nextIdx
        }
        self = bytes
    }

    /// Lowercase hexadecimal representation (`64` chars for 32-byte keys/roots, `128` chars for 64-byte Ed25519 signatures).
    var atelierHexLowerString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
