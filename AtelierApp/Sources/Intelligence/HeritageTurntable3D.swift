import Foundation
import Combine
import SwiftUI
import AppKit
import SceneKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import simd
#if arch(arm64) && canImport(RealityKit)
import RealityKit
#endif
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Calibrated Turntable Studio Lighting Presets

/// Calibrated Planckian PBR lighting environments for 3D footwear & tailored garment inspection.
public enum TurntableLightingPreset: String, CaseIterable, Identifiable, Sendable {
    case daylight
    case goldenHour
    case eveningTungsten

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .daylight:
            return "Daylight (5600K)"
        case .goldenHour:
            return "Golden Hour (3800K)"
        case .eveningTungsten:
            return "Evening Tungsten (2850K)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .daylight:
            return "Daylight"
        case .goldenHour:
            return "Golden Hour"
        case .eveningTungsten:
            return "Tungsten"
        }
    }

    public var kelvinTemperature: Int {
        switch self {
        case .daylight:
            return 5600
        case .goldenHour:
            return 3800
        case .eveningTungsten:
            return 2850
        }
    }

    public var colorTemperatureKelvin: Int {
        kelvinTemperature
    }

    public var sfSymbol: String {
        switch self {
        case .daylight:
            return "sun.max.fill"
        case .goldenHour:
            return "sun.horizon.fill"
        case .eveningTungsten:
            return "lamp.desk.fill"
        }
    }

    fileprivate var keyIntensity: CGFloat {
        switch self {
        case .daylight: return 1260
        case .goldenHour: return 1340
        case .eveningTungsten: return 1180
        }
    }

    fileprivate var fillIntensity: CGFloat {
        switch self {
        case .daylight: return 460
        case .goldenHour: return 380
        case .eveningTungsten: return 260
        }
    }

    fileprivate var rimIntensity: CGFloat {
        switch self {
        case .daylight: return 640
        case .goldenHour: return 760
        case .eveningTungsten: return 590
        }
    }

    fileprivate var ambientIntensity: CGFloat {
        switch self {
        case .daylight: return 270
        case .goldenHour: return 215
        case .eveningTungsten: return 165
        }
    }

    fileprivate var fillTintColor: NSColor {
        switch self {
        case .daylight:
            return NSColor(calibratedRed: 0.89, green: 0.94, blue: 1.00, alpha: 1.0)
        case .goldenHour:
            return NSColor(calibratedRed: 0.98, green: 0.87, blue: 0.76, alpha: 1.0)
        case .eveningTungsten:
            return NSColor(calibratedRed: 0.94, green: 0.76, blue: 0.58, alpha: 1.0)
        }
    }

    fileprivate var rimTintColor: NSColor {
        switch self {
        case .daylight:
            return NSColor(calibratedRed: 0.96, green: 0.98, blue: 1.00, alpha: 1.0)
        case .goldenHour:
            return NSColor(calibratedRed: 1.00, green: 0.80, blue: 0.54, alpha: 1.0)
        case .eveningTungsten:
            return NSColor(calibratedRed: 1.00, green: 0.70, blue: 0.42, alpha: 1.0)
        }
    }
}

public enum HeritageTurntableError: LocalizedError, Sendable, Equatable {
    case inputNotFound(URL)
    case insufficientImagesForPhotogrammetry(foundCount: Int)
    case videoFrameExtractionFailed(String)
    case photogrammetryUnsupportedOnHost
    case reconstructionFailed(String)
    case reconstructionCancelled
    case assetImportFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .inputNotFound(let url):
            return "3D capture input does not exist at \(url.path)."
        case .insufficientImagesForPhotogrammetry(let count):
            return "Photogrammetry requires at least 12 overlapping orbit photos (found \(count))."
        case .videoFrameExtractionFailed(let reason):
            return "Unable to extract turntable orbit frames from video: \(reason)"
        case .photogrammetryUnsupportedOnHost:
            return "RealityKit Object Capture requires Apple Silicon with hardware Metal acceleration. You can still import pre-captured .usdz, .obj, or .scn models."
        case .reconstructionFailed(let reason):
            return "3D reconstruction failed: \(reason)"
        case .reconstructionCancelled:
            return "3D photogrammetry reconstruction was cancelled."
        case .assetImportFailed(let url):
            return "Unable to import or transcode 3D model asset \(url.lastPathComponent)."
        }
    }
}

// MARK: - RealityKit Photogrammetry & 3D Asset Ingestion Coordinator

/// Coordinates on-device `RealityKit.PhotogrammetrySession` USDZ reconstruction from 30–60 orbit
/// photographs or turntable video captures, as well as direct `.usdz` / `.obj` / `.scn` / `.dae` asset import.
///
/// Strictly guarded with `#if arch(arm64) && canImport(RealityKit)` so Universal2 (`arm64 + x86_64`) builds succeed cleanly.
@MainActor
public final class PhotogrammetryReconstructionCoordinator: ObservableObject {

    public static let shared = PhotogrammetryReconstructionCoordinator()

    public var isSupportedOnHost: Bool {
        #if arch(arm64) && canImport(RealityKit)
        return PhotogrammetrySession.isSupported
        #else
        return false
        #endif
    }

    @Published public private(set) var isReconstructing: Bool = false
    @Published public private(set) var progress: Double = 0.0
    @Published public private(set) var statusMessage: String = "Ready"

    private static let supportedDirect3DExtensions: Set<String> = ["usdz", "usda", "usdc", "obj", "scn", "dae"]
    private static let supportedRasterExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff"]
    private static let supportedVideoExtensions: Set<String> = ["mov", "mp4", "m4v"]

    public init() {}

    /// Reconstructs a `.usdz` heritage turntable model from `folderURL` (supporting 30–60 orbit photos,
    /// an orbit turntable `.mov`/`.mp4` video, or direct passthrough/transcoding of a pre-captured `.usdz`/`.obj`/`.scn`).
    public func reconstructModel(
        fromInputFolder folderURL: URL,
        outputUsdzURL: URL
    ) async throws -> URL {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folderURL.path, isDirectory: &isDir) else {
            throw HeritageTurntableError.inputNotFound(folderURL)
        }

        isReconstructing = true
        progress = 0.02
        statusMessage = "Inspecting capture inputs…"
        defer {
            isReconstructing = false
        }

        try fm.createDirectory(at: outputUsdzURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        // 1) Direct single-file input: either a pre-captured 3D asset (.usdz/.obj/.scn/.dae) or an orbit video (.mov/.mp4)
        if !isDir.boolValue {
            let ext = folderURL.pathExtension.lowercased()
            if Self.supportedDirect3DExtensions.contains(ext) {
                return try importPreCaptured3DAsset(from: folderURL, to: outputUsdzURL)
            } else if Self.supportedVideoExtensions.contains(ext) {
                let tempFramesDir = fm.temporaryDirectory
                    .appendingPathComponent("com.wardrobeatelier.photogrammetry-frames-\(UUID().uuidString)", isDirectory: true)
                defer { try? fm.removeItem(at: tempFramesDir) }
                statusMessage = "Extracting 48 orbit keyframes from video…"
                try await Self.extractOrbitFrames(fromVideoURL: folderURL, destinationFolder: tempFramesDir, targetFrameCount: 48)
                progress = 0.15
                return try await runPhotogrammetrySession(inputFolder: tempFramesDir, outputUsdzURL: outputUsdzURL, isSequential: true)
            } else {
                throw HeritageTurntableError.assetImportFailed(folderURL)
            }
        }

        // 2) Directory input: inspect contents for existing 3D model, orbit video, or 30–60 orbit still images
        let contents = (try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let imageFiles = contents.filter { Self.supportedRasterExtensions.contains($0.pathExtension.lowercased()) }
        let direct3DFiles = contents.filter { Self.supportedDirect3DExtensions.contains($0.pathExtension.lowercased()) }
        let videoFiles = contents.filter { Self.supportedVideoExtensions.contains($0.pathExtension.lowercased()) }

        // If the folder holds a pre-captured .usdz/.obj/.scn asset (and not a multi-photo photogrammetry capture set), import it directly
        if imageFiles.count < 12, let preCaptured = direct3DFiles.first {
            return try importPreCaptured3DAsset(from: preCaptured, to: outputUsdzURL)
        }

        // If the folder contains a turntable orbit video instead of still frames, extract keyframes automatically
        if imageFiles.count < 12, let orbitVideo = videoFiles.first {
            let tempFramesDir = fm.temporaryDirectory
                .appendingPathComponent("com.wardrobeatelier.photogrammetry-frames-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: tempFramesDir) }
            statusMessage = "Extracting 48 orbit keyframes from turntable video…"
            try await Self.extractOrbitFrames(fromVideoURL: orbitVideo, destinationFolder: tempFramesDir, targetFrameCount: 48)
            progress = 0.15
            return try await runPhotogrammetrySession(inputFolder: tempFramesDir, outputUsdzURL: outputUsdzURL, isSequential: true)
        }

        guard imageFiles.count >= 12 else {
            statusMessage = "Insufficient orbit photos (\(imageFiles.count))."
            throw HeritageTurntableError.insufficientImagesForPhotogrammetry(foundCount: imageFiles.count)
        }

        return try await runPhotogrammetrySession(
            inputFolder: folderURL,
            outputUsdzURL: outputUsdzURL,
            isSequential: false
        )
    }

    /// Directly imports or transcodes a pre-captured `.usdz`, `.obj`, `.scn`, or `.dae` 3D model into `outputURL`.
    public func importPreCaptured3DAsset(from sourceURL: URL, to outputURL: URL) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw HeritageTurntableError.inputNotFound(sourceURL)
        }

        statusMessage = "Importing pre-captured 3D model…"
        progress = 0.55

        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: outputURL.path) {
            try fm.removeItem(at: outputURL)
        }

        let srcExt = sourceURL.pathExtension.lowercased()
        let dstExt = outputURL.pathExtension.lowercased()

        if srcExt == dstExt || srcExt == "usdz" {
            let targetURL = srcExt == "usdz" && dstExt != "usdz"
                ? outputURL.deletingPathExtension().appendingPathExtension("usdz")
                : outputURL
            if fm.fileExists(atPath: targetURL.path) {
                try fm.removeItem(at: targetURL)
            }
            try fm.copyItem(at: sourceURL, to: targetURL)
            progress = 1.0
            statusMessage = "Imported 3D heritage asset"
            return targetURL
        }

        // Convert .obj / .scn / .dae into SceneKit scene and export to outputURL (.usdz or .scn)
        guard let scene = try? SCNScene(url: sourceURL, options: [
            .checkConsistency: true,
            .flattenScene: false
        ]) else {
            throw HeritageTurntableError.assetImportFailed(sourceURL)
        }

        let wrote = scene.write(to: outputURL, options: nil, delegate: nil, progressHandler: nil)
        if !wrote {
            // Fallback: copy original file preserving its native extension alongside output directory
            let fallbackURL = outputURL.deletingPathExtension().appendingPathExtension(srcExt)
            if fm.fileExists(atPath: fallbackURL.path) {
                try fm.removeItem(at: fallbackURL)
            }
            try fm.copyItem(at: sourceURL, to: fallbackURL)
            progress = 1.0
            statusMessage = "Imported 3D model (\(srcExt.uppercased()))"
            return fallbackURL
        }

        progress = 1.0
        statusMessage = "Converted & archived USDZ turntable"
        return outputURL
    }

    // MARK: - Apple Silicon RealityKit Photogrammetry Execution

    private func runPhotogrammetrySession(
        inputFolder: URL,
        outputUsdzURL: URL,
        isSequential: Bool
    ) async throws -> URL {
        #if arch(arm64) && canImport(RealityKit)
        guard PhotogrammetrySession.isSupported else {
            statusMessage = "Photogrammetry unsupported on this Mac."
            throw HeritageTurntableError.photogrammetryUnsupportedOnHost
        }

        if FileManager.default.fileExists(atPath: outputUsdzURL.path) {
            try? FileManager.default.removeItem(at: outputUsdzURL)
        }

        var configuration = PhotogrammetrySession.Configuration()
        configuration.sampleOrdering = isSequential ? .sequential : .unordered
        configuration.featureSensitivity = .normal

        statusMessage = "Initializing RealityKit Object Capture…"
        let session: PhotogrammetrySession
        do {
            session = try PhotogrammetrySession(input: inputFolder, configuration: configuration)
        } catch {
            statusMessage = "Failed to initialize photogrammetry session."
            throw HeritageTurntableError.reconstructionFailed(error.localizedDescription)
        }

        let request = PhotogrammetrySession.Request.modelFile(url: outputUsdzURL, detail: .medium)
        do {
            try session.process(requests: [request])
        } catch {
            statusMessage = "Unable to start photogrammetry request."
            throw HeritageTurntableError.reconstructionFailed(error.localizedDescription)
        }

        statusMessage = "Reconstructing 3D PBR mesh & textures…"
        var finalizedURL: URL = outputUsdzURL

        do {
            for try await output in session.outputs {
                switch output {
                case .inputComplete:
                    statusMessage = "All orbit photographs ingested — solving camera poses…"

                case .requestProgress(_, let fractionComplete):
                    let clamped = min(max(fractionComplete, 0.0), 1.0)
                    progress = max(progress, clamped)
                    let pct = Int((clamped * 100.0).rounded())
                    statusMessage = "Reconstructing 3D mesh & PBR material maps (\(pct)%)…"

                case .requestComplete(_, let result):
                    if case .modelFile(let writtenURL) = result {
                        finalizedURL = writtenURL
                    }
                    progress = 1.0
                    statusMessage = "3D heritage turntable ready"

                case .requestError(_, let error):
                    statusMessage = "Reconstruction error: \(error.localizedDescription)"
                    throw HeritageTurntableError.reconstructionFailed(error.localizedDescription)

                case .processingComplete:
                    progress = 1.0
                    statusMessage = "3D heritage turntable ready"
                    return finalizedURL

                case .processingCancelled:
                    statusMessage = "Cancelled"
                    throw HeritageTurntableError.reconstructionCancelled

                case .automaticDownsampling:
                    statusMessage = "Optimizing high-resolution orbit frames for unified memory…"

                default:
                    break
                }
            }
        } catch let turntableErr as HeritageTurntableError {
            throw turntableErr
        } catch {
            statusMessage = "Reconstruction failed: \(error.localizedDescription)"
            throw HeritageTurntableError.reconstructionFailed(error.localizedDescription)
        }

        guard FileManager.default.fileExists(atPath: finalizedURL.path) else {
            throw HeritageTurntableError.reconstructionFailed("Photogrammetry finished without writing USDZ output.")
        }
        return finalizedURL
        #else
        _ = inputFolder
        _ = outputUsdzURL
        _ = isSequential
        statusMessage = "Photogrammetry requires Apple Silicon."
        throw HeritageTurntableError.photogrammetryUnsupportedOnHost
        #endif
    }

    // MARK: - Orbit Video Keyframe Extractor

    nonisolated private static func extractOrbitFrames(
        fromVideoURL videoURL: URL,
        destinationFolder: URL,
        targetFrameCount: Int
    ) async throws {
        try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        let asset = AVURLAsset(url: videoURL)
        let durationTime = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(durationTime)
        guard durationSeconds.isFinite, durationSeconds > 0.4 else {
            throw HeritageTurntableError.videoFrameExtractionFailed("Orbit video duration is too short.")
        }

        let frameCount = min(max(targetFrameCount, 24), 60)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2560, height: 2560)
        let tolerance = CMTime(seconds: 0.04, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var extracted = 0
        for idx in 0..<frameCount {
            let t = durationSeconds * (Double(idx) + 0.5) / Double(frameCount)
            let sampleTime = CMTime(seconds: t, preferredTimescale: 600)
            guard let (cgImage, _) = try? await generator.image(at: sampleTime) else {
                continue
            }
            let frameURL = destinationFolder.appendingPathComponent(String(format: "orbit_%03d.jpg", idx))
            if let dest = CGImageDestinationCreateWithURL(
                frameURL as CFURL,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) {
                let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.94]
                CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
                if CGImageDestinationFinalize(dest) {
                    extracted += 1
                }
            }
        }

        guard extracted >= 12 else {
            throw HeritageTurntableError.videoFrameExtractionFailed("Only \(extracted) readable frames could be decoded.")
        }
    }
}

// MARK: - Interactive 60–120fps Metal/SceneKit Heritage Turntable Viewer

/// Interactive 60–120fps PBR 3D viewer supporting trackpad orbit, pinch-to-zoom, optional slow
/// showroom rotation, and live Planckian Kelvin switching across Daylight (5600K), Golden Hour (3800K),
/// and Evening Tungsten (2850K).
public struct HeritageTurntable3DView: View {
    @Environment(\.atelierPalette) private var palette

    public let modelURL: URL
    public let garmentTitle: String

    @State private var lightingPreset: TurntableLightingPreset
    @State private var isAutoRotating: Bool = true
    @State private var resetCameraToken: Int = 0
    @State private var loadErrorMessage: String? = nil

    public init(
        modelURL: URL,
        garmentTitle: String,
        initialPreset: TurntableLightingPreset = .goldenHour
    ) {
        self.modelURL = modelURL
        self.garmentTitle = garmentTitle
        self._lightingPreset = State(initialValue: initialPreset)
    }

    public var body: some View {
        ZStack {
            turntableBackdrop

            TurntableSceneKitRepresentable(
                modelURL: modelURL,
                lightingPreset: lightingPreset,
                isAutoRotating: isAutoRotating,
                isDarkTheme: palette.isDark,
                resetCameraToken: resetCameraToken,
                onLoadError: { err in
                    loadErrorMessage = err
                }
            )

            if let loadErrorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(palette.inkTertiary)
                    Text("3D Asset Preview Unavailable")
                        .font(AtelierTypography.cardTitle)
                        .foregroundStyle(palette.inkPrimary)
                    Text(loadErrorMessage)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
                .padding(20)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.surfaceElevated.opacity(0.92))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 1)
                )
            }

            VStack {
                topStudioHeaderBar
                Spacer()
                bottomLightingControlBar
            }
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.borderHairline, lineWidth: 1)
        )
    }

    private var turntableBackdrop: some View {
        let warmthHue: Double = {
            switch lightingPreset {
            case .daylight: return 225.0
            case .goldenHour: return 68.0
            case .eveningTungsten: return 48.0
            }
        }()
        let glowColor = OklchColorEngine.displayP3Color(
            l: palette.isDark ? 0.25 : 0.94,
            c: palette.isDark ? 0.038 : 0.025,
            hDegrees: warmthHue,
            opacity: 0.85
        )
        return ZStack {
            palette.surfaceInset
            RadialGradient(
                colors: [glowColor, palette.surfaceInset],
                center: .center,
                startRadius: 24,
                endRadius: 360
            )
            .animation(.easeInOut(duration: 0.35), value: lightingPreset)
        }
    }

    private var topStudioHeaderBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("3D HERITAGE TURNTABLE")
                    .font(AtelierTypography.sectionEyebrow)
                    .tracking(0.7)
                    .foregroundStyle(palette.accentLeather)
                Text(garmentTitle)
                    .font(AtelierTypography.cardTitle)
                    .foregroundStyle(palette.inkPrimary)
                    .lineLimit(1)
            }

            Spacer()

            Text("\(lightingPreset.kelvinTemperature)K")
                .font(AtelierTypography.monoSmall)
                .foregroundStyle(palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(palette.surfaceElevated.opacity(0.88)))
                .overlay(Capsule().strokeBorder(palette.borderHairline, lineWidth: 0.75))

            Button {
                isAutoRotating.toggle()
            } label: {
                Image(systemName: isAutoRotating ? "pause.circle.fill" : "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isAutoRotating ? palette.accentLeather : palette.inkSecondary)
                    .padding(6)
                    .background(Circle().fill(palette.surfaceElevated.opacity(0.88)))
            }
            .buttonStyle(.plain)
            .help(isAutoRotating ? "Pause turntable rotation" : "Resume slow showroom rotation")

            Button {
                resetCameraToken &+= 1
            } label: {
                Image(systemName: "viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.inkSecondary)
                    .padding(6.5)
                    .background(Circle().fill(palette.surfaceElevated.opacity(0.88)))
            }
            .buttonStyle(.plain)
            .help("Reset camera orbit & zoom")
        }
    }

    private var bottomLightingControlBar: some View {
        HStack(spacing: 6) {
            ForEach(TurntableLightingPreset.allCases) { preset in
                let isSelected = (preset == lightingPreset)
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        lightingPreset = preset
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: preset.sfSymbol)
                            .font(.system(size: 11, weight: .semibold))
                        Text(preset.displayTitle)
                            .font(AtelierTypography.microBadge)
                    }
                    .foregroundStyle(isSelected ? Color.white : palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isSelected ? palette.accentLeather : palette.surfaceElevated.opacity(0.86))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isSelected ? Color.clear : palette.borderHairline, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text("Drag to orbit · Pinch to zoom")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkTertiary)
        }
    }
}

// MARK: - Native AppKit SCNView Bridge (120Hz ProMotion Metal PBR Rig)

private struct TurntableSceneKitRepresentable: NSViewRepresentable {
    let modelURL: URL
    let lightingPreset: TurntableLightingPreset
    let isAutoRotating: Bool
    let isDarkTheme: Bool
    let resetCameraToken: Int
    let onLoadError: (String?) -> Void

    final class Coordinator {
        var loadedModelURL: URL?
        var lastResetToken: Int = 0
        weak var turntableSubjectNode: SCNNode?
        weak var cameraNode: SCNNode?
        weak var keyLightNode: SCNNode?
        weak var fillLightNode: SCNNode?
        weak var rimLightNode: SCNNode?
        weak var ambientLightNode: SCNNode?
        weak var plinthMaterial: SCNMaterial?
        var defaultCameraPosition = SIMD3<Float>(0.0, 0.72, 2.65)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SCNView {
        let scnView = SCNView(frame: .zero, options: [
            SCNView.Option.preferredRenderingAPI.rawValue: NSNumber(value: SCNRenderingAPI.metal.rawValue)
        ])
        scnView.preferredFramesPerSecond = 120
        scnView.antialiasingMode = .multisampling4X
        scnView.allowsCameraControl = true
        scnView.defaultCameraController.interactionMode = .orbitTurntable
        scnView.defaultCameraController.inertiaEnabled = true
        scnView.defaultCameraController.maximumVerticalAngle = 82.0
        scnView.defaultCameraController.minimumVerticalAngle = -35.0
        scnView.autoenablesDefaultLighting = false
        scnView.backgroundColor = .clear
        scnView.isJitteringEnabled = true

        loadSceneIfNeeded(into: scnView, coordinator: context.coordinator)
        applyLighting(lightingPreset, isDarkTheme: isDarkTheme, coordinator: context.coordinator)
        applyAutoRotation(isAutoRotating, scnView: scnView, coordinator: context.coordinator)
        return scnView
    }

    func updateNSView(_ scnView: SCNView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.loadedModelURL != modelURL {
            loadSceneIfNeeded(into: scnView, coordinator: coordinator)
        }
        applyLighting(lightingPreset, isDarkTheme: isDarkTheme, coordinator: coordinator)
        applyAutoRotation(isAutoRotating, scnView: scnView, coordinator: coordinator)

        if coordinator.lastResetToken != resetCameraToken {
            coordinator.lastResetToken = resetCameraToken
            resetCamera(on: scnView, coordinator: coordinator)
        }
    }

    private func loadSceneIfNeeded(into scnView: SCNView, coordinator: Coordinator) {
        coordinator.loadedModelURL = modelURL
        let rootScene = SCNScene()

        // Studio Camera Rig
        let camera = SCNCamera()
        camera.fieldOfView = 36.0
        camera.zNear = 0.05
        camera.zFar = 50.0
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false

        let camNode = SCNNode()
        camNode.name = "atelierStudioCamera"
        camNode.camera = camera
        camNode.simdPosition = coordinator.defaultCameraPosition
        camNode.simdLook(at: SIMD3<Float>(0.0, 0.25, 0.0))
        rootScene.rootNode.addChildNode(camNode)
        coordinator.cameraNode = camNode

        // Subtle Architectural Showroom Plinth
        let plinth = SCNCylinder(radius: 1.05, height: 0.045)
        plinth.radialSegmentCount = 64
        let plinthMat = SCNMaterial()
        plinthMat.lightingModel = .physicallyBased
        plinthMat.roughness.contents = NSNumber(value: 0.68)
        plinthMat.metalness.contents = NSNumber(value: 0.04)
        plinth.materials = [plinthMat]
        coordinator.plinthMaterial = plinthMat

        let plinthNode = SCNNode(geometry: plinth)
        plinthNode.simdPosition = SIMD3<Float>(0.0, -0.58, 0.0)
        rootScene.rootNode.addChildNode(plinthNode)

        // 3-Point Calibrated PBR Lighting Nodes (Key + Fill + Specular Rim + Ambient Bounce)
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.color = NSColor.white
        keyLight.castsShadow = true
        keyLight.shadowMode = .deferred
        keyLight.shadowSampleCount = 8
        keyLight.shadowRadius = 5.5
        keyLight.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.28)
        let keyNode = SCNNode()
        keyNode.light = keyLight
        keyNode.simdEulerAngles = SIMD3<Float>(-0.72, 0.62, 0.0)
        rootScene.rootNode.addChildNode(keyNode)
        coordinator.keyLightNode = keyNode

        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.castsShadow = false
        let fillNode = SCNNode()
        fillNode.light = fillLight
        fillNode.simdEulerAngles = SIMD3<Float>(-0.28, -0.95, 0.0)
        rootScene.rootNode.addChildNode(fillNode)
        coordinator.fillLightNode = fillNode

        let rimLight = SCNLight()
        rimLight.type = .directional
        rimLight.castsShadow = false
        let rimNode = SCNNode()
        rimNode.light = rimLight
        rimNode.simdEulerAngles = SIMD3<Float>(-0.55, 2.75, 0.0)
        rootScene.rootNode.addChildNode(rimNode)
        coordinator.rimLightNode = rimNode

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        rootScene.rootNode.addChildNode(ambientNode)
        coordinator.ambientLightNode = ambientNode

        // Turntable Pivot Container
        let turntableSubject = SCNNode()
        turntableSubject.name = "turntableSubject"
        rootScene.rootNode.addChildNode(turntableSubject)
        coordinator.turntableSubjectNode = turntableSubject

        if FileManager.default.fileExists(atPath: modelURL.path),
           let assetScene = try? SCNScene(url: modelURL, options: [.checkConsistency: true]) {
            let modelContainer = SCNNode()
            for child in assetScene.rootNode.childNodes {
                modelContainer.addChildNode(child.clone())
            }

            // Normalize arbitrary USDZ / OBJ asset scale and center cleanly onto showroom plinth
            let (minBound, maxBound) = modelContainer.boundingBox
            let dx = Float(maxBound.x - minBound.x)
            let dy = Float(maxBound.y - minBound.y)
            let dz = Float(maxBound.z - minBound.z)
            let maxSpan = max(max(dx, dy), max(dz, 1e-4))
            let targetSpan: Float = 1.35
            let uniformScale = targetSpan / maxSpan

            let centerX = Float(minBound.x + maxBound.x) * 0.5
            let minY = Float(minBound.y)
            let centerZ = Float(minBound.z + maxBound.z) * 0.5

            modelContainer.simdScale = SIMD3<Float>(repeating: uniformScale)
            modelContainer.simdPosition = SIMD3<Float>(
                -centerX * uniformScale,
                -0.555 - minY * uniformScale,
                -centerZ * uniformScale
            )
            turntableSubject.addChildNode(modelContainer)
            DispatchQueue.main.async {
                onLoadError(nil)
            }
        } else {
            let msg = FileManager.default.fileExists(atPath: modelURL.path)
                ? "Could not parse 3D geometry in \(modelURL.lastPathComponent)."
                : "Model file not found at \(modelURL.lastPathComponent)."
            DispatchQueue.main.async {
                onLoadError(msg)
            }
        }

        scnView.scene = rootScene
        scnView.pointOfView = camNode
    }

    private func applyLighting(
        _ preset: TurntableLightingPreset,
        isDarkTheme: Bool,
        coordinator: Coordinator
    ) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.28

        let kelvin = CGFloat(preset.kelvinTemperature)
        if let key = coordinator.keyLightNode?.light {
            key.temperature = kelvin
            key.intensity = preset.keyIntensity
        }
        if let fill = coordinator.fillLightNode?.light {
            fill.color = preset.fillTintColor
            fill.temperature = kelvin
            fill.intensity = preset.fillIntensity
        }
        if let rim = coordinator.rimLightNode?.light {
            rim.color = preset.rimTintColor
            rim.temperature = kelvin
            rim.intensity = preset.rimIntensity
        }
        if let ambient = coordinator.ambientLightNode?.light {
            ambient.color = preset.fillTintColor
            ambient.temperature = kelvin
            ambient.intensity = preset.ambientIntensity
        }
        if let plinthMat = coordinator.plinthMaterial {
            plinthMat.diffuse.contents = isDarkTheme
                ? NSColor(calibratedRed: 0.16, green: 0.13, blue: 0.11, alpha: 1.0)
                : NSColor(calibratedRed: 0.92, green: 0.90, blue: 0.86, alpha: 1.0)
        }

        SCNTransaction.commit()
    }

    private func applyAutoRotation(
        _ enabled: Bool,
        scnView: SCNView,
        coordinator: Coordinator
    ) {
        guard let subject = coordinator.turntableSubjectNode else { return }
        let actionKey = "heritageShowroomSpin"
        if enabled {
            if subject.action(forKey: actionKey) == nil {
                let spin = SCNAction.repeatForever(
                    SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2.0, z: 0, duration: 20.0)
                )
                subject.runAction(spin, forKey: actionKey)
            }
            scnView.rendersContinuously = true
        } else {
            subject.removeAction(forKey: actionKey)
            scnView.rendersContinuously = false
        }
    }

    private func resetCamera(on scnView: SCNView, coordinator: Coordinator) {
        guard let camNode = coordinator.cameraNode else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.35
        camNode.simdPosition = coordinator.defaultCameraPosition
        camNode.simdLook(at: SIMD3<Float>(0.0, 0.25, 0.0))
        scnView.pointOfView = camNode
        scnView.defaultCameraController.target = SCNVector3(0, 0.25, 0)
        SCNTransaction.commit()
    }
}
