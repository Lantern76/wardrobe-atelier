import Foundation
import Combine
import CryptoKit
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Opt-In Intelligence Tier & Pack Contracts

public enum IntelligenceTierId: String, CaseIterable, Identifiable, Codable, Sendable {
    case tier0
    case tier1
    case tier2

    public var id: String { rawValue }
}

public enum ModelPackInstallState: Equatable, Sendable {
    case builtInActive
    case notInstalled
    case downloading(progress: Double, downloadedBytes: Int64, totalBytes: Int64)
    case verifyingChecksum
    case installed(installedAt: Date, diskBytes: Int64)
    case failed(reason: String)

    public var isAvailableForExecution: Bool {
        switch self {
        case .builtInActive, .installed:
            return true
        case .notInstalled, .downloading, .verifyingChecksum, .failed:
            return false
        }
    }
}

public struct ModelPackDescriptor: Identifiable, Equatable, Sendable {
    public let id: IntelligenceTierId
    public let title: String
    public let subtitle: String
    public let estimatedSizeBytes: Int64
    public let recommendedMinMemoryGiB: Int
    public let requiresAppleSilicon: Bool
    public let capabilities: [String]
    public let expectedSha256Hex: String
    public let artifactFilename: String
    public let downloadURL: URL?

    public init(
        id: IntelligenceTierId,
        title: String,
        subtitle: String,
        estimatedSizeBytes: Int64,
        recommendedMinMemoryGiB: Int,
        requiresAppleSilicon: Bool,
        capabilities: [String],
        expectedSha256Hex: String,
        artifactFilename: String,
        downloadURL: URL?
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.estimatedSizeBytes = estimatedSizeBytes
        self.recommendedMinMemoryGiB = recommendedMinMemoryGiB
        self.requiresAppleSilicon = requiresAppleSilicon
        self.capabilities = capabilities
        self.expectedSha256Hex = expectedSha256Hex
        self.artifactFilename = artifactFilename
        self.downloadURL = downloadURL
    }
}

public enum ModelPackError: LocalizedError, Sendable, Equatable {
    case cannotModifyBuiltInTier0
    case unknownTierDescriptor(IntelligenceTierId)
    case offlineFolderNotFound(URL)
    case offlinePathIsNotDirectory(URL)
    case missingOfflineManifest(URL)
    case invalidManifestStructure(String)
    case unsafeRelativePath(String)
    case referencedFileMissing(String)
    case checksumMismatch(file: String, expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case .cannotModifyBuiltInTier0:
            return "Tier 0 uses built-in macOS Vision frameworks (0 MB) and cannot be deleted or overwritten."
        case .unknownTierDescriptor(let tier):
            return "No descriptor registered for \(tier.rawValue)."
        case .offlineFolderNotFound(let url):
            return "Offline model pack folder does not exist at \(url.path)."
        case .offlinePathIsNotDirectory(let url):
            return "Selected offline import path \(url.lastPathComponent) is not a folder."
        case .missingOfflineManifest(let url):
            return "Offline folder \(url.lastPathComponent) is missing manifest.json, SHA256SUMS, or verified pack archive."
        case .invalidManifestStructure(let detail):
            return "Invalid offline pack manifest: \(detail)"
        case .unsafeRelativePath(let relPath):
            return "Rejected unsafe relative path '\(relPath)' in offline pack manifest."
        case .referencedFileMissing(let relPath):
            return "Manifest references missing file '\(relPath)'."
        case .checksumMismatch:
            return "Checksum mismatch — partial files purged."
        }
    }
}

// MARK: - Opt-In Intelligence Pack Manager (Zero Bundled Weights & Zero Unprompted Network Calls)

/// Manages local inspection, explicit opt-in resumable downloading, streaming `CryptoKit.SHA256` verification,
/// 1-click deletion, and 100% air-gapped offline folder import for modular Apple Silicon intelligence packs.
///
/// **Architectural Privacy & Zero-Bloat Guarantee**:
/// `init()` performs **zero** network calls and does not instantiate `URLSession`. Network activity can only
/// begin when the user explicitly triggers `startExplicitDownload(for:)`.
@MainActor
public final class ModelPackManager: NSObject, ObservableObject {

    public static let shared = ModelPackManager()

    public let physicalMemoryGiB: Int
    public let isAppleSilicon: Bool

    @Published public private(set) var states: [IntelligenceTierId: ModelPackInstallState]
    public let descriptors: [ModelPackDescriptor]

    private let customRootDirectory: URL?
    private var downloadSession: URLSession?
    private var sessionDelegateProxy: DownloadSessionDelegateProxy?
    private var activeDownloadTasks: [IntelligenceTierId: URLSessionDownloadTask] = [:]

    public static let defaultDescriptors: [ModelPackDescriptor] = [
        ModelPackDescriptor(
            id: .tier0,
            title: "Tier 0 · Built-In Apple Vision Core",
            subtitle: "0 MB overhead · Always active via native macOS Vision & CoreImage",
            estimatedSizeBytes: 0,
            recommendedMinMemoryGiB: 8,
            requiresAppleSilicon: false,
            capabilities: [
                "Sub-pixel garment foreground cutout & strictly masked perceptual OKLCH palette",
                "Receipt, PDF invoice & care-tag OCR (financials, carrier, tracking, fiber composition)",
                "Chrono-Patina homographic registration (< 2px alignment drift)",
                "Fiducial flat-lay millimeter measurement (ISO ID-1 card & A4 calibration)"
            ],
            expectedSha256Hex: "",
            artifactFilename: "",
            downloadURL: nil
        ),
        ModelPackDescriptor(
            id: .tier1,
            title: "Tier 1 · Semantic Search & Vision Tagger",
            subtitle: "~450 MB opt-in pack · Local SigLIP-2 embeddings + 4-bit Vision Tagger",
            estimatedSizeBytes: 471_859_200,
            recommendedMinMemoryGiB: 8,
            requiresAppleSilicon: true,
            capabilities: [
                "On-device SigLIP-2 embeddings for < 20ms LanceDB semantic wardrobe search",
                "Reverse editorial photo lookup across your local archive",
                "2D UMAP Style Constellation clustering coordinates",
                "Automated fabric sheen, weave & silhouette tagging"
            ],
            expectedSha256Hex: "8f4b2e9c1d7a6035e2c4b8f19a307d5e6c12f8a49b03d7e51c6a8f2049d3b7e1",
            artifactFilename: "atelier-tier1-siglip2-q4.tar.zst",
            downloadURL: URL(string: "https://models.wardrobeatelier.app/v2/tier1/atelier-tier1-siglip2-q4.tar.zst")
        ),
        ModelPackDescriptor(
            id: .tier2,
            title: "Tier 2 · Bespoke Stylist VLM & Studio Relighting",
            subtitle: "~3.8 GB opt-in pack · 4-bit MLX VLM + IC-Light Studio Relighting (16 GB+ recommended)",
            estimatedSizeBytes: 4_080_218_931,
            recommendedMinMemoryGiB: 16,
            requiresAppleSilicon: true,
            capabilities: [
                "4-bit MLX Vision-Language Watchlist Acquisition Simulator & gap analysis",
                "IC-Light studio relighting & shadow harmonization across spatial outfit canvases",
                "Deep seasonal capsule critique & bespoke dress-code verification"
            ],
            expectedSha256Hex: "3c9a7f15e2d84b06a1f3c97e52b80d4f6a1c3e89b702d5f41e8a6c309b4d72e5",
            artifactFilename: "atelier-tier2-mlx-vlm-iclight-q4.tar.zst",
            downloadURL: URL(string: "https://models.wardrobeatelier.app/v2/tier2/atelier-tier2-mlx-vlm-iclight-q4.tar.zst")
        )
    ]

    public override convenience init() {
        self.init(customRootDirectory: nil, customDescriptors: nil)
    }

    public init(
        customRootDirectory: URL?,
        customDescriptors: [ModelPackDescriptor]? = nil
    ) {
        let memBytes = ProcessInfo.processInfo.physicalMemory
        self.physicalMemoryGiB = Int(memBytes / (1024 * 1024 * 1024))
        #if arch(arm64)
        self.isAppleSilicon = true
        #else
        self.isAppleSilicon = false
        #endif
        self.customRootDirectory = customRootDirectory
        self.descriptors = customDescriptors ?? Self.defaultDescriptors
        self.states = [
            .tier0: .builtInActive,
            .tier1: .notInstalled,
            .tier2: .notInstalled
        ]
        super.init()

        // STRICT PRIVACY GUARDRAIL: Local filesystem inspection ONLY — zero network calls on init!
        refreshLocalInstallStates()
    }

    // MARK: - State & Directory Queries

    public func state(for tier: IntelligenceTierId) -> ModelPackInstallState {
        if tier == .tier0 {
            return .builtInActive
        }
        return states[tier] ?? .notInstalled
    }

    public func isTierInstalled(_ tier: IntelligenceTierId) -> Bool {
        switch state(for: tier) {
        case .builtInActive, .installed:
            return true
        case .notInstalled, .downloading, .verifyingChecksum, .failed:
            return false
        }
    }

    public func descriptor(for tier: IntelligenceTierId) -> ModelPackDescriptor? {
        descriptors.first { $0.id == tier }
    }

    public func meetsHardwareRecommendation(for tier: IntelligenceTierId) -> Bool {
        guard let desc = descriptor(for: tier) else { return false }
        if desc.requiresAppleSilicon && !isAppleSilicon {
            return false
        }
        return physicalMemoryGiB >= desc.recommendedMinMemoryGiB
    }

    /// Canonical local storage directory: `~/Library/Application Support/com.wardrobeatelier.app/models/`
    public func modelsRootDirectory() -> URL {
        if let customRootDirectory {
            return customRootDirectory
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("com.wardrobeatelier.app", isDirectory: true)
            .appendingPathComponent("models", isDirectory: true)
    }

    public func tierDirectory(for tier: IntelligenceTierId) -> URL {
        modelsRootDirectory().appendingPathComponent(tier.rawValue, isDirectory: true)
    }

    /// Scans `modelsRootDirectory()` strictly offline to hydrate installed pack states without network calls.
    public func refreshLocalInstallStates() {
        var nextStates: [IntelligenceTierId: ModelPackInstallState] = [
            .tier0: .builtInActive
        ]
        let fm = FileManager.default

        for tier in [IntelligenceTierId.tier1, .tier2] {
            if activeDownloadTasks[tier] != nil, let existing = states[tier] {
                nextStates[tier] = existing
                continue
            }

            let dir = tierDirectory(for: tier)
            let receiptURL = dir.appendingPathComponent(ModelPackIntegrity.receiptFilename)
            if let receiptData = try? Data(contentsOf: receiptURL),
               let receipt = try? JSONDecoder().decode(InstalledPackReceipt.self, from: receiptData),
               receipt.tierId == tier.rawValue,
               ModelPackIntegrity.verifyInstalledFilesExist(in: dir, receipt: receipt, fileManager: fm) {
                let liveBytes = ModelPackIntegrity.computeDirectoryDiskBytes(at: dir, fileManager: fm)
                nextStates[tier] = .installed(
                    installedAt: Date(timeIntervalSince1970: receipt.installedAtEpochSeconds),
                    diskBytes: max(liveBytes, receipt.diskBytes)
                )
            } else {
                nextStates[tier] = .notInstalled
            }
        }

        states = nextStates
    }

    // MARK: - Explicit User-Initiated Resumable Download & Checksum Verification

    /// Starts or resumes a model pack transfer **only** when explicitly invoked by a user action in Settings.
    /// Streams `CryptoKit.SHA256` verification on completion and immediately purges partial/corrupt files on mismatch.
    public func startExplicitDownload(for tier: IntelligenceTierId) {
        guard tier != .tier0 else {
            states[.tier0] = .builtInActive
            return
        }
        guard activeDownloadTasks[tier] == nil else {
            return
        }
        guard let desc = descriptor(for: tier) else {
            states[tier] = .failed(reason: "Missing pack descriptor for \(tier.rawValue).")
            return
        }
        guard let downloadURL = desc.downloadURL else {
            states[tier] = .failed(reason: "No download endpoint configured for \(desc.title).")
            return
        }

        do {
            try FileManager.default.createDirectory(at: stagingDirectory(), withIntermediateDirectories: true)
        } catch {
            states[tier] = .failed(reason: "Unable to prepare local staging directory: \(error.localizedDescription)")
            return
        }

        let (session, proxy) = ensureExplicitDownloadSession()
        states[tier] = .downloading(
            progress: 0.0,
            downloadedBytes: 0,
            totalBytes: max(1, desc.estimatedSizeBytes)
        )

        let resumeFile = resumeDataFileURL(for: tier)
        let task: URLSessionDownloadTask
        if let savedResumeData = try? Data(contentsOf: resumeFile), !savedResumeData.isEmpty {
            try? FileManager.default.removeItem(at: resumeFile)
            task = session.downloadTask(withResumeData: savedResumeData)
        } else {
            var request = URLRequest(url: downloadURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            task = session.downloadTask(with: request)
        }

        activeDownloadTasks[tier] = task
        proxy.register(taskIdentifier: task.taskIdentifier, for: tier, stagingDirectory: stagingDirectory())
        task.resume()
    }

    /// Cancels an in-flight download, preserving resumable byte state when provided by `URLSession`.
    public func cancelDownload(for tier: IntelligenceTierId) {
        guard tier != .tier0 else { return }
        guard let task = activeDownloadTasks.removeValue(forKey: tier) else {
            if case .downloading = state(for: tier) {
                states[tier] = .notInstalled
            }
            return
        }

        sessionDelegateProxy?.markIntentionallyCancelled(taskIdentifier: task.taskIdentifier)
        let resumeTargetURL = resumeDataFileURL(for: tier)
        let stagingDir = stagingDirectory()

        task.cancel(byProducingResumeData: { resumeData in
            guard let resumeData, !resumeData.isEmpty else { return }
            try? FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            try? resumeData.write(to: resumeTargetURL, options: .atomic)
        })

        states[tier] = .notInstalled
    }

    // MARK: - 1-Click Local Pack Deletion

    /// Immediately removes all weights, receipts, and cached resume data for `tier` from local disk.
    public func deleteInstalledPack(for tier: IntelligenceTierId) throws {
        guard tier != .tier0 else {
            throw ModelPackError.cannotModifyBuiltInTier0
        }

        if let activeTask = activeDownloadTasks.removeValue(forKey: tier) {
            sessionDelegateProxy?.markIntentionallyCancelled(taskIdentifier: activeTask.taskIdentifier)
            activeTask.cancel()
        }

        let fm = FileManager.default
        let dir = tierDirectory(for: tier)
        if fm.fileExists(atPath: dir.path) {
            try fm.removeItem(at: dir)
        }
        let resumeFile = resumeDataFileURL(for: tier)
        if fm.fileExists(atPath: resumeFile.path) {
            try? fm.removeItem(at: resumeFile)
        }

        states[tier] = .notInstalled
    }

    // MARK: - 100% Offline Air-Gapped Local Folder Import

    /// Validates an offline model pack folder against its `manifest.json`, `SHA256SUMS`, or canonical
    /// descriptor SHA-256 digest using `CryptoKit.SHA256` and copies verified files into `models/<tier>/`
    /// with **zero** network access.
    public func importOfflinePackFolder(from folderURL: URL, for tier: IntelligenceTierId) throws {
        guard tier != .tier0 else {
            throw ModelPackError.cannotModifyBuiltInTier0
        }
        guard let desc = descriptor(for: tier) else {
            throw ModelPackError.unknownTierDescriptor(tier)
        }

        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folderURL.path, isDirectory: &isDir) else {
            let err = ModelPackError.offlineFolderNotFound(folderURL)
            states[tier] = .failed(reason: err.localizedDescription)
            throw err
        }
        guard isDir.boolValue else {
            let err = ModelPackError.offlinePathIsNotDirectory(folderURL)
            states[tier] = .failed(reason: err.localizedDescription)
            throw err
        }

        states[tier] = .verifyingChecksum

        let stagingRoot = stagingDirectory()
        let tempImportDir = stagingRoot.appendingPathComponent("offline-\(tier.rawValue)-\(UUID().uuidString)", isDirectory: true)

        do {
            let expectedEntries = try ModelPackIntegrity.resolveOfflineManifestEntries(
                in: folderURL,
                descriptor: desc,
                fileManager: fm
            )

            try fm.createDirectory(at: tempImportDir, withIntermediateDirectories: true)
            var verifiedHashes = [String: String]()
            var totalBytes: Int64 = 0

            for (relPath, expectedHex) in expectedEntries {
                try ModelPackIntegrity.validateSafeRelativePath(relPath)
                let srcFile = folderURL.appendingPathComponent(relPath)
                guard fm.fileExists(atPath: srcFile.path) else {
                    throw ModelPackError.referencedFileMissing(relPath)
                }

                let (actualHex, byteSize) = try ModelPackIntegrity.computeStreamingSHA256AndSize(of: srcFile)
                guard actualHex == expectedHex.lowercased() else {
                    throw ModelPackError.checksumMismatch(
                        file: relPath,
                        expected: expectedHex.lowercased(),
                        actual: actualHex
                    )
                }

                let dstFile = tempImportDir.appendingPathComponent(relPath)
                try fm.createDirectory(at: dstFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: srcFile, to: dstFile)
                verifiedHashes[relPath] = actualHex
                totalBytes += byteSize
            }

            let now = Date()
            let receipt = InstalledPackReceipt(
                tierId: tier.rawValue,
                installedAtEpochSeconds: now.timeIntervalSince1970,
                diskBytes: totalBytes,
                verifiedFiles: verifiedHashes,
                importedOffline: true
            )
            let receiptData = try JSONEncoder().encode(receipt)
            try receiptData.write(
                to: tempImportDir.appendingPathComponent(ModelPackIntegrity.receiptFilename),
                options: .atomic
            )

            let finalTierDir = tierDirectory(for: tier)
            try fm.createDirectory(at: modelsRootDirectory(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: finalTierDir.path) {
                try fm.removeItem(at: finalTierDir)
            }
            try fm.moveItem(at: tempImportDir, to: finalTierDir)

            let finalDiskBytes = max(totalBytes, ModelPackIntegrity.computeDirectoryDiskBytes(at: finalTierDir, fileManager: fm))
            states[tier] = .installed(installedAt: now, diskBytes: finalDiskBytes)
        } catch {
            // Abort & immediately purge any partial staging artifacts on checksum or validation failure
            if fm.fileExists(atPath: tempImportDir.path) {
                try? fm.removeItem(at: tempImportDir)
            }
            if let packError = error as? ModelPackError, case .checksumMismatch = packError {
                purgePartialArtifacts(for: tier)
                states[tier] = .failed(reason: "Checksum mismatch — partial files purged.")
            } else {
                states[tier] = .failed(reason: error.localizedDescription)
            }
            throw error
        }
    }

    // MARK: - Internal Session & Verification Lifecycle

    private func stagingDirectory() -> URL {
        modelsRootDirectory().appendingPathComponent(".staging", isDirectory: true)
    }

    private func resumeDataFileURL(for tier: IntelligenceTierId) -> URL {
        stagingDirectory().appendingPathComponent("resume-\(tier.rawValue).dat")
    }

    private func purgePartialArtifacts(for tier: IntelligenceTierId) {
        let fm = FileManager.default
        let dir = tierDirectory(for: tier)
        if fm.fileExists(atPath: dir.path) {
            try? fm.removeItem(at: dir)
        }
        let resumeURL = resumeDataFileURL(for: tier)
        if fm.fileExists(atPath: resumeURL.path) {
            try? fm.removeItem(at: resumeURL)
        }
    }

    private func ensureExplicitDownloadSession() -> (URLSession, DownloadSessionDelegateProxy) {
        if let existingSession = downloadSession, let existingProxy = sessionDelegateProxy {
            return (existingSession, existingProxy)
        }
        let proxy = DownloadSessionDelegateProxy(owner: self)
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 2
        let session = URLSession(configuration: config, delegate: proxy, delegateQueue: nil)
        self.sessionDelegateProxy = proxy
        self.downloadSession = session
        return (session, proxy)
    }

    fileprivate func handleDownloadProgress(
        for tier: IntelligenceTierId,
        downloadedBytes: Int64,
        expectedBytes: Int64
    ) {
        guard activeDownloadTasks[tier] != nil else { return }
        let fallbackTotal = descriptor(for: tier)?.estimatedSizeBytes ?? 0
        let effectiveTotal = expectedBytes > 0 ? expectedBytes : max(downloadedBytes, fallbackTotal)
        let progress: Double
        if effectiveTotal > 0 {
            progress = min(max(Double(downloadedBytes) / Double(effectiveTotal), 0.0), 0.999)
        } else {
            progress = 0.0
        }
        states[tier] = .downloading(
            progress: progress,
            downloadedBytes: downloadedBytes,
            totalBytes: effectiveTotal
        )
    }

    fileprivate func handleDownloadFailure(
        for tier: IntelligenceTierId,
        reason: String,
        resumeData: Data?
    ) {
        activeDownloadTasks.removeValue(forKey: tier)
        if let resumeData, !resumeData.isEmpty {
            try? FileManager.default.createDirectory(at: stagingDirectory(), withIntermediateDirectories: true)
            try? resumeData.write(to: resumeDataFileURL(for: tier), options: .atomic)
        }
        states[tier] = .failed(reason: reason)
    }

    fileprivate func verifyAndFinalizeDownloadedFile(
        stagedFileURL: URL,
        for tier: IntelligenceTierId
    ) async {
        activeDownloadTasks.removeValue(forKey: tier)
        let fm = FileManager.default

        guard let desc = descriptor(for: tier) else {
            try? fm.removeItem(at: stagedFileURL)
            states[tier] = .failed(reason: "Missing descriptor for \(tier.rawValue).")
            return
        }

        states[tier] = .verifyingChecksum
        let expectedHex = desc.expectedSha256Hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let verificationResult: Result<(sha256Hex: String, byteSize: Int64), any Error> = await Task.detached(priority: .utility) {
            Result(catching: {
                try ModelPackIntegrity.computeStreamingSHA256AndSize(of: stagedFileURL)
            })
        }.value

        switch verificationResult {
        case .failure(let error):
            try? fm.removeItem(at: stagedFileURL)
            purgePartialArtifacts(for: tier)
            states[tier] = .failed(reason: "Checksum verification error: \(error.localizedDescription)")

        case .success(let (actualHex, byteSize)):
            guard !expectedHex.isEmpty, actualHex == expectedHex else {
                // CRITICAL GUARDRAIL: Immediately purge corrupt/partial files on SHA-256 mismatch!
                try? fm.removeItem(at: stagedFileURL)
                purgePartialArtifacts(for: tier)
                states[tier] = .failed(reason: "Checksum mismatch — partial files purged.")
                return
            }

            let tempInstallDir = stagingDirectory()
                .appendingPathComponent("install-\(tier.rawValue)-\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: tempInstallDir, withIntermediateDirectories: true)
                let artifactName = desc.artifactFilename.isEmpty ? "\(tier.rawValue).pack" : desc.artifactFilename
                let targetArtifactURL = tempInstallDir.appendingPathComponent(artifactName)
                try fm.moveItem(at: stagedFileURL, to: targetArtifactURL)

                let now = Date()
                let receipt = InstalledPackReceipt(
                    tierId: tier.rawValue,
                    installedAtEpochSeconds: now.timeIntervalSince1970,
                    diskBytes: byteSize,
                    verifiedFiles: [artifactName: actualHex],
                    importedOffline: false
                )
                let receiptData = try JSONEncoder().encode(receipt)
                try receiptData.write(
                    to: tempInstallDir.appendingPathComponent(ModelPackIntegrity.receiptFilename),
                    options: .atomic
                )

                let finalDir = tierDirectory(for: tier)
                try fm.createDirectory(at: modelsRootDirectory(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: finalDir.path) {
                    try fm.removeItem(at: finalDir)
                }
                try fm.moveItem(at: tempInstallDir, to: finalDir)
                try? fm.removeItem(at: resumeDataFileURL(for: tier))

                states[tier] = .installed(installedAt: now, diskBytes: byteSize)
            } catch {
                try? fm.removeItem(at: stagedFileURL)
                try? fm.removeItem(at: tempInstallDir)
                states[tier] = .failed(reason: "Failed to finalize verified model pack: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Non-Isolated URLSessionDownloadDelegate Proxy

private final class DownloadSessionDelegateProxy: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

    private struct TaskContext {
        let tier: IntelligenceTierId
        let stagingDirectory: URL
        var completedDownloadCallback: Bool
        var intentionallyCancelled: Bool
    }

    private let lock = NSLock()
    private var tasks: [Int: TaskContext] = [:]
    private weak var owner: ModelPackManager?

    init(owner: ModelPackManager) {
        self.owner = owner
        super.init()
    }

    func register(taskIdentifier: Int, for tier: IntelligenceTierId, stagingDirectory: URL) {
        lock.lock()
        tasks[taskIdentifier] = TaskContext(
            tier: tier,
            stagingDirectory: stagingDirectory,
            completedDownloadCallback: false,
            intentionallyCancelled: false
        )
        lock.unlock()
    }

    func markIntentionallyCancelled(taskIdentifier: Int) {
        lock.lock()
        tasks[taskIdentifier]?.intentionallyCancelled = true
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        lock.lock()
        let ctx = tasks[downloadTask.taskIdentifier]
        lock.unlock()

        guard let ctx, !ctx.intentionallyCancelled else { return }
        let manager = owner
        let tier = ctx.tier
        Task { @MainActor in
            manager?.handleDownloadProgress(
                for: tier,
                downloadedBytes: totalBytesWritten,
                expectedBytes: totalBytesExpectedToWrite
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        lock.lock()
        guard var ctx = tasks[downloadTask.taskIdentifier] else {
            lock.unlock()
            return
        }
        ctx.completedDownloadCallback = true
        tasks[downloadTask.taskIdentifier] = ctx
        lock.unlock()

        guard !ctx.intentionallyCancelled else {
            try? FileManager.default.removeItem(at: location)
            return
        }

        let manager = owner
        let tier = ctx.tier

        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            try? FileManager.default.removeItem(at: location)
            Task { @MainActor in
                manager?.handleDownloadFailure(
                    for: tier,
                    reason: "Download failed with HTTP \(httpResponse.statusCode).",
                    resumeData: nil
                )
            }
            return
        }

        // Synchronously move CFNetwork's ephemeral temp file before this callback returns
        let fm = FileManager.default
        let stagedFile = ctx.stagingDirectory
            .appendingPathComponent("part-\(tier.rawValue)-\(UUID().uuidString.lowercased()).bin")
        do {
            try fm.createDirectory(at: ctx.stagingDirectory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: stagedFile.path) {
                try fm.removeItem(at: stagedFile)
            }
            try fm.moveItem(at: location, to: stagedFile)
        } catch {
            Task { @MainActor in
                manager?.handleDownloadFailure(
                    for: tier,
                    reason: "Failed to stage downloaded pack: \(error.localizedDescription)",
                    resumeData: nil
                )
            }
            return
        }

        Task { @MainActor in
            await manager?.verifyAndFinalizeDownloadedFile(stagedFileURL: stagedFile, for: tier)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: (any Error)?
    ) {
        lock.lock()
        let ctx = tasks.removeValue(forKey: task.taskIdentifier)
        lock.unlock()

        guard let ctx, !ctx.intentionallyCancelled else { return }
        guard let error else { return }
        if ctx.completedDownloadCallback { return }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }

        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let manager = owner
        let tier = ctx.tier
        let message = error.localizedDescription

        Task { @MainActor in
            manager?.handleDownloadFailure(for: tier, reason: message, resumeData: resumeData)
        }
    }
}

// MARK: - Non-Isolated Streaming SHA-256 & Offline Manifest Validator

private struct InstalledPackReceipt: Codable, Sendable {
    let tierId: String
    let installedAtEpochSeconds: TimeInterval
    let diskBytes: Int64
    let verifiedFiles: [String: String]
    let importedOffline: Bool
}

private enum ModelPackIntegrity {

    static let receiptFilename = ".atelier_pack_receipt.json"

    static func computeStreamingSHA256AndSize(of fileURL: URL) throws -> (sha256Hex: String, byteSize: Int64) {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        var totalBytes: Int64 = 0
        let chunkSize = 1_048_576 // 1 MiB streaming buffer

        while true {
            var shouldStop = false
            var readError: (any Error)?
            autoreleasepool {
                do {
                    if let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                        hasher.update(data: chunk)
                        totalBytes += Int64(chunk.count)
                    } else {
                        shouldStop = true
                    }
                } catch {
                    readError = error
                    shouldStop = true
                }
            }
            if let readError {
                throw readError
            }
            if shouldStop {
                break
            }
        }

        let digest = hasher.finalize()
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return (hex, totalBytes)
    }

    static func validateSafeRelativePath(_ relPath: String) throws {
        let trimmed = relPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("~"),
              !trimmed.contains("\\") else {
            throw ModelPackError.unsafeRelativePath(relPath)
        }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        for comp in components {
            if comp.isEmpty || comp == "." || comp == ".." {
                throw ModelPackError.unsafeRelativePath(relPath)
            }
        }
    }

    static func isValidSha256Hex(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 64 else { return false }
        return trimmed.unicodeScalars.allSatisfy { scalar in
            ("0"..."9").contains(scalar) || ("a"..."f").contains(scalar) || ("A"..."F").contains(scalar)
        }
    }

    /// Parses offline checksum manifests in `folderURL`:
    /// 1) `manifest.json` (`{"files": {"path": "sha256"}}`, `{"entries": [{"path": "...", "sha256": "..."}]}`, or `{"artifactFilename": "...", "sha256": "..."}`)
    /// 2) `SHA256SUMS` or `checksums.sha256` (`<64-hex>  <relative-path>`)
    /// 3) Direct `descriptor.artifactFilename` verified against `descriptor.expectedSha256Hex`
    static func resolveOfflineManifestEntries(
        in folderURL: URL,
        descriptor: ModelPackDescriptor,
        fileManager: FileManager
    ) throws -> [(path: String, sha256: String)] {
        let manifestJsonURL = folderURL.appendingPathComponent("manifest.json")
        if fileManager.fileExists(atPath: manifestJsonURL.path) {
            let data = try Data(contentsOf: manifestJsonURL)
            guard let jsonObj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ModelPackError.invalidManifestStructure("manifest.json root must be a JSON object.")
            }

            var resolved = [(String, String)]()

            if let filesMap = jsonObj["files"] as? [String: String] {
                for (path, hex) in filesMap.sorted(by: { $0.key < $1.key }) {
                    guard isValidSha256Hex(hex) else {
                        throw ModelPackError.invalidManifestStructure("Invalid SHA-256 digest for '\(path)'.")
                    }
                    resolved.append((path, hex.lowercased()))
                }
            } else if let entriesList = jsonObj["entries"] as? [[String: Any]] {
                for item in entriesList {
                    guard let path = (item["path"] as? String) ?? (item["file"] as? String),
                          let hex = (item["sha256"] as? String) ?? (item["expectedSha256Hex"] as? String),
                          isValidSha256Hex(hex) else {
                        throw ModelPackError.invalidManifestStructure("Malformed entry in manifest.json 'entries'.")
                    }
                    resolved.append((path, hex.lowercased()))
                }
            } else if let hex = (jsonObj["sha256"] as? String) ?? (jsonObj["expectedSha256Hex"] as? String) {
                let filename = (jsonObj["artifactFilename"] as? String)
                    ?? (jsonObj["filename"] as? String)
                    ?? (jsonObj["artifact"] as? String)
                    ?? descriptor.artifactFilename
                guard !filename.isEmpty, isValidSha256Hex(hex) else {
                    throw ModelPackError.invalidManifestStructure("Missing valid filename or 64-char SHA-256 hex.")
                }
                resolved.append((filename, hex.lowercased()))
            }

            guard !resolved.isEmpty else {
                throw ModelPackError.invalidManifestStructure("manifest.json listed zero verifiable files.")
            }
            return resolved
        }

        for sumsName in ["SHA256SUMS", "checksums.sha256"] {
            let sumsURL = folderURL.appendingPathComponent(sumsName)
            if fileManager.fileExists(atPath: sumsURL.path) {
                let content = try String(contentsOf: sumsURL, encoding: .utf8)
                var resolved = [(String, String)]()
                for rawLine in content.components(separatedBy: .newlines) {
                    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                    if line.isEmpty || line.hasPrefix("#") { continue }
                    let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
                    guard parts.count == 2 else {
                        throw ModelPackError.invalidManifestStructure("Malformed line in \(sumsName).")
                    }
                    let hex = String(parts[0])
                    var relPath = String(parts[1]).trimmingCharacters(in: .whitespaces)
                    if relPath.hasPrefix("*") {
                        relPath.removeFirst()
                    }
                    guard isValidSha256Hex(hex), !relPath.isEmpty else {
                        throw ModelPackError.invalidManifestStructure("Invalid digest or filename in \(sumsName).")
                    }
                    resolved.append((relPath, hex.lowercased()))
                }
                guard !resolved.isEmpty else {
                    throw ModelPackError.invalidManifestStructure("\(sumsName) contained zero file entries.")
                }
                return resolved
            }
        }

        if !descriptor.artifactFilename.isEmpty && isValidSha256Hex(descriptor.expectedSha256Hex) {
            let directArtifact = folderURL.appendingPathComponent(descriptor.artifactFilename)
            if fileManager.fileExists(atPath: directArtifact.path) {
                return [(descriptor.artifactFilename, descriptor.expectedSha256Hex.lowercased())]
            }
        }

        throw ModelPackError.missingOfflineManifest(folderURL)
    }

    static func verifyInstalledFilesExist(
        in tierDir: URL,
        receipt: InstalledPackReceipt,
        fileManager: FileManager
    ) -> Bool {
        guard !receipt.verifiedFiles.isEmpty else { return false }
        for relPath in receipt.verifiedFiles.keys {
            let fileURL = tierDir.appendingPathComponent(relPath)
            guard let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value,
                  size > 0 else {
                return false
            }
        }
        return true
    }

    static func computeDirectoryDiskBytes(at dirURL: URL, fileManager: FileManager) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if fileURL.lastPathComponent == receiptFilename { continue }
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
