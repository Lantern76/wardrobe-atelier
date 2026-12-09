import Foundation
import AppKit
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision
import simd
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Patina Registration Public Contracts

/// Sub-2px homographic / affine registration result aligning a candidate Chrono-Patina photograph
/// onto an archival reference photograph of the same garment or pair of boots.
public struct PatinaRegistrationResult: @unchecked Sendable {
    public var alignedImage: NSImage
    public var alignedPngURL: URL
    public var dx: Float
    public var dy: Float
    public var rotationRad: Float

    public init(
        alignedImage: NSImage,
        alignedPngURL: URL,
        dx: Float,
        dy: Float,
        rotationRad: Float
    ) {
        self.alignedImage = alignedImage
        self.alignedPngURL = alignedPngURL
        self.dx = dx
        self.dy = dy
        self.rotationRad = rotationRad
    }
}

public enum PatinaAlignmentError: LocalizedError, Sendable, Equatable {
    case referenceFileNotFound(URL)
    case candidateFileNotFound(URL)
    case imageDecodeFailed(URL)
    case warpRenderFailed
    case pngWriteFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .referenceFileNotFound(let url):
            return "Reference patina photo not found at \(url.path)."
        case .candidateFileNotFound(let url):
            return "Candidate patina photo not found at \(url.path)."
        case .imageDecodeFailed(let url):
            return "Failed to decode patina photograph \(url.lastPathComponent)."
        case .warpRenderFailed:
            return "CoreImage failed to render registered patina image."
        case .pngWriteFailed(let url):
            return "Failed to write registered patina PNG to \(url.path)."
        }
    }
}

// MARK: - Patina Homography & Translational Registration Engine

public enum PatinaAlignmentEngine {

    /// Registers `candidateURL` onto `referenceURL` using `VNHomographicImageRegistrationRequest`
    /// (with `VNTranslationalImageRegistrationRequest` and sub-pixel gradient correlation fallbacks)
    /// and warps via CoreImage (`CIPerspectiveTransform` / `CIAffineTransform`) to match reference dimensions.
    public static func align(
        candidateURL: URL,
        toReferenceURL referenceURL: URL
    ) async throws -> PatinaRegistrationResult {
        guard FileManager.default.fileExists(atPath: referenceURL.path) else {
            throw PatinaAlignmentError.referenceFileNotFound(referenceURL)
        }
        guard FileManager.default.fileExists(atPath: candidateURL.path) else {
            throw PatinaAlignmentError.candidateFileNotFound(candidateURL)
        }

        return try await Task.detached(priority: .userInitiated) {
            guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                throw PatinaAlignmentError.warpRenderFailed
            }
            let ciContext = CIContext(options: [
                .workingColorSpace: srgbSpace,
                .outputColorSpace: srgbSpace,
                .highQualityDownsample: true
            ])

            let referenceCG = try decodeOrientedCGImage(
                from: referenceURL,
                maxDimension: 3072,
                ciContext: ciContext,
                colorSpace: srgbSpace
            )
            let rawCandidateCG = try decodeOrientedCGImage(
                from: candidateURL,
                maxDimension: 3072,
                ciContext: ciContext,
                colorSpace: srgbSpace
            )

            let refW = referenceCG.width
            let refH = referenceCG.height
            guard refW > 1, refH > 1 else {
                throw PatinaAlignmentError.imageDecodeFailed(referenceURL)
            }
            let refExtent = CGRect(x: 0, y: 0, width: refW, height: refH)

            // Normalize candidate resolution to reference dimensions before registration
            let normalizedCandidateCG: CGImage
            if rawCandidateCG.width == refW && rawCandidateCG.height == refH {
                normalizedCandidateCG = rawCandidateCG
            } else {
                let scaleX = CGFloat(refW) / CGFloat(max(1, rawCandidateCG.width))
                let scaleY = CGFloat(refH) / CGFloat(max(1, rawCandidateCG.height))
                let scaledCI = CIImage(cgImage: rawCandidateCG)
                    .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                    .cropped(to: refExtent)
                guard let scaled = ciContext.createCGImage(
                    scaledCI,
                    from: refExtent,
                    format: .RGBA8,
                    colorSpace: srgbSpace
                ) else {
                    throw PatinaAlignmentError.warpRenderFailed
                }
                normalizedCandidateCG = scaled
            }

            // Collect candidate warps from Apple Vision Homographic + Translational registration
            var candidates: [CandidateWarp] = [.identity]
            let visionWarps = performVisionRegistration(
                candidateCG: normalizedCandidateCG,
                referenceCG: referenceCG,
                width: CGFloat(refW),
                height: CGFloat(refH)
            )
            candidates.append(contentsOf: visionWarps)

            // If running in a headless CI VM where Vision returned no non-identity transforms,
            // also include a pure-CPU sub-pixel 2D gradient cross-correlation translation estimate.
            if visionWarps.isEmpty {
                if let cpuShift = estimateSubpixelGradientTranslation(
                    candidateCG: normalizedCandidateCG,
                    referenceCG: referenceCG,
                    colorSpace: srgbSpace
                ) {
                    candidates.append(.affine(CGAffineTransform(translationX: cpuShift.dx, y: cpuShift.dy)))
                }
            } else {
                // Also include CPU sub-pixel gradient fallback as a safety competitor against noisy perspective warps
                if let cpuShift = estimateSubpixelGradientTranslation(
                    candidateCG: normalizedCandidateCG,
                    referenceCG: referenceCG,
                    colorSpace: srgbSpace
                ) {
                    candidates.append(.affine(CGAffineTransform(translationX: cpuShift.dx, y: cpuShift.dy)))
                }
            }

            // Photometrically verify candidate warps on a patination-invariant 96x96 zero-mean luminance grid
            let candidateCI = CIImage(cgImage: normalizedCandidateCG)
            let referenceLuma = extractVerificationGrid(
                from: CIImage(cgImage: referenceCG),
                sourceExtent: refExtent,
                ciContext: ciContext,
                colorSpace: srgbSpace
            )

            var winningWarp: CandidateWarp = .identity
            var bestScore = scoreCandidateWarp(
                .identity,
                candidateCI: candidateCI,
                refExtent: refExtent,
                referenceLuma: referenceLuma,
                ciContext: ciContext,
                colorSpace: srgbSpace
            )

            for warp in candidates.dropFirst() {
                let score = scoreCandidateWarp(
                    warp,
                    candidateCI: candidateCI,
                    refExtent: refExtent,
                    referenceLuma: referenceLuma,
                    ciContext: ciContext,
                    colorSpace: srgbSpace
                )
                // Require genuine correlation gain over identity/current best
                if score > bestScore + 1e-4 {
                    bestScore = score
                    winningWarp = warp
                }
            }

            // Render full-resolution registered image with clamped-border backdrop to eliminate seam artifacts
            let warpedOutputCI = applyWarp(winningWarp, to: candidateCI, extent: refExtent, fillBorders: true)
            guard let alignedCG = ciContext.createCGImage(
                warpedOutputCI,
                from: refExtent,
                format: .RGBA8,
                colorSpace: srgbSpace
            ) else {
                throw PatinaAlignmentError.warpRenderFailed
            }

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("com.wardrobeatelier.patina", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let alignedURL = tempDir.appendingPathComponent("patina-aligned-\(UUID().uuidString.lowercased()).png")
            try writePNG(cgImage: alignedCG, to: alignedURL)

            let kinematics = computeCenterKinematics(for: winningWarp, width: CGFloat(refW), height: CGFloat(refH))
            let nsImage = NSImage(cgImage: alignedCG, size: NSSize(width: refW, height: refH))

            return PatinaRegistrationResult(
                alignedImage: nsImage,
                alignedPngURL: alignedURL,
                dx: kinematics.dx,
                dy: kinematics.dy,
                rotationRad: kinematics.rotationRad
            )
        }.value
    }
}

// MARK: - Internal Registration, Homography Validation & Photometric Verification

private extension PatinaAlignmentEngine {

    enum CandidateWarp {
        case identity
        case affine(CGAffineTransform)
        case perspective(
            matrix: matrix_float3x3,
            bottomLeft: CGPoint,
            bottomRight: CGPoint,
            topRight: CGPoint,
            topLeft: CGPoint
        )
    }

    static func decodeOrientedCGImage(
        from url: URL,
        maxDimension: Int,
        ciContext: CIContext,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary) else {
            if let nsImg = NSImage(contentsOf: url),
               let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return cg
            }
            throw PatinaAlignmentError.imageDecodeFailed(url)
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let nativeW = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let nativeH = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let orientRaw = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1

        if max(nativeW, nativeH) > maxDimension || orientRaw != 1 {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(maxDimension, min(max(nativeW, nativeH), maxDimension))
            ]
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                return oriented
            }
        }

        guard let rawCG = CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        ) else {
            throw PatinaAlignmentError.imageDecodeFailed(url)
        }

        if orientRaw != 1, let cgOrient = CGImagePropertyOrientation(rawValue: orientRaw) {
            let orientedCI = CIImage(cgImage: rawCG).oriented(cgOrient)
            let normalized = orientedCI.transformed(
                by: CGAffineTransform(
                    translationX: -orientedCI.extent.origin.x,
                    y: -orientedCI.extent.origin.y
                )
            )
            if let rendered = ciContext.createCGImage(
                normalized,
                from: normalized.extent.integral,
                format: .RGBA8,
                colorSpace: colorSpace
            ) {
                return rendered
            }
        }
        return rawCG
    }

    static func performVisionRegistration(
        candidateCG: CGImage,
        referenceCG: CGImage,
        width: CGFloat,
        height: CGFloat
    ) -> [CandidateWarp] {
        let homographicReq = VNHomographicImageRegistrationRequest(targetedCGImage: candidateCG, options: [:])
        let translationalReq = VNTranslationalImageRegistrationRequest(targetedCGImage: candidateCG, options: [:])

        let handler = VNImageRequestHandler(cgImage: referenceCG, options: [:])
        var succeeded = false
        do {
            try handler.perform([homographicReq, translationalReq])
            succeeded = true
        } catch {
            homographicReq.usesCPUOnly = true
            translationalReq.usesCPUOnly = true
            let cpuHandler = VNImageRequestHandler(cgImage: referenceCG, options: [:])
            if (try? cpuHandler.perform([homographicReq, translationalReq])) != nil {
                succeeded = true
            }
        }

        guard succeeded else { return [] }
        var warps = [CandidateWarp]()

        // 1) Homographic candidates (forward & inverse, pixel-space & normalized-conjugated)
        if let homoObs = (homographicReq as VNRequest).results?.first as? VNImageHomographicAlignmentObservation {
            let H = homoObs.warpTransform
            if let forward = buildValidPerspectiveWarp(from: H, width: width, height: height) {
                warps.append(forward)
            }
            let detH = simd_determinant(H)
            if abs(detH) > 1e-6 {
                let invH = simd_inverse(H)
                if let inverseWarp = buildValidPerspectiveWarp(from: invH, width: width, height: height) {
                    warps.append(inverseWarp)
                }
            }
        }

        // 2) Translational fallback candidates
        if let transObs = (translationalReq as VNRequest).results?.first as? VNImageTranslationAlignmentObservation {
            let t = transObs.alignmentTransform
            if t.tx.isFinite && t.ty.isFinite &&
                abs(t.tx) <= width * 0.45 && abs(t.ty) <= height * 0.45 {
                warps.append(.affine(t))
                if abs(t.tx) > 0.25 || abs(t.ty) > 0.25 {
                    warps.append(.affine(t.inverted()))
                }
            }
        }

        return warps
    }

    static func projectPoint(_ m: matrix_float3x3, x: Float, y: Float) -> CGPoint? {
        let v = m * SIMD3<Float>(x, y, 1.0)
        guard v.z.isFinite, abs(v.z) > 1e-5 else { return nil }
        let px = CGFloat(v.x / v.z)
        let py = CGFloat(v.y / v.z)
        guard px.isFinite, py.isFinite else { return nil }
        return CGPoint(x: px, y: py)
    }

    static func buildValidPerspectiveWarp(
        from rawMatrix: matrix_float3x3,
        width: CGFloat,
        height: CGFloat
    ) -> CandidateWarp? {
        let wF = Float(width)
        let hF = Float(height)
        guard wF > 1, hF > 1 else { return nil }

        // Detect if matrix was expressed in normalized [0..1] coordinates vs pixel coordinates
        let m: matrix_float3x3
        let h22 = abs(rawMatrix.columns.2.z) > 1e-6 ? rawMatrix.columns.2.z : 1.0
        let normTx = abs(rawMatrix.columns.2.x / h22)
        let normTy = abs(rawMatrix.columns.2.y / h22)
        let perspX = abs(rawMatrix.columns.0.z / h22)
        let perspY = abs(rawMatrix.columns.1.z / h22)

        if normTx < 0.8 && normTy < 0.8 && (perspX > 0.02 || perspY > 0.02) {
            let toPixels = matrix_float3x3(columns: (
                SIMD3<Float>(wF, 0, 0),
                SIMD3<Float>(0, hF, 0),
                SIMD3<Float>(0, 0, 1)
            ))
            let fromPixels = matrix_float3x3(columns: (
                SIMD3<Float>(1.0 / wF, 0, 0),
                SIMD3<Float>(0, 1.0 / hF, 0),
                SIMD3<Float>(0, 0, 1)
            ))
            m = toPixels * rawMatrix * fromPixels
        } else {
            m = rawMatrix
        }

        guard let bl = projectPoint(m, x: 0, y: 0),
              let br = projectPoint(m, x: wF, y: 0),
              let tr = projectPoint(m, x: wF, y: hF),
              let tl = projectPoint(m, x: 0, y: hF) else {
            return nil
        }

        // Bound check: prevent extreme projective blow-up
        let maxOutX = width * 1.45
        let maxOutY = height * 1.45
        for pt in [bl, br, tr, tl] {
            if pt.x < -maxOutX || pt.x > width + maxOutX ||
                pt.y < -maxOutY || pt.y > height + maxOutY {
                return nil
            }
        }

        // Strict counter-clockwise convexity check (bl -> br -> tr -> tl)
        func crossZ(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
            (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }

        let c0 = crossZ(bl, br, tr)
        let c1 = crossZ(br, tr, tl)
        let c2 = crossZ(tr, tl, bl)
        let c3 = crossZ(tl, bl, br)
        guard c0 > 0, c1 > 0, c2 > 0, c3 > 0 else {
            return nil
        }

        let quadArea = 0.5 * abs(
            (bl.x * br.y - br.x * bl.y) +
            (br.x * tr.y - tr.x * br.y) +
            (tr.x * tl.y - tl.x * tr.y) +
            (tl.x * bl.y - bl.x * tl.y)
        )
        let refArea = width * height
        guard quadArea >= refArea * 0.42 && quadArea <= refArea * 2.40 else {
            return nil
        }

        return .perspective(
            matrix: m,
            bottomLeft: bl,
            bottomRight: br,
            topRight: tr,
            topLeft: tl
        )
    }

    static func applyWarp(
        _ warp: CandidateWarp,
        to candidateCI: CIImage,
        extent: CGRect,
        fillBorders: Bool
    ) -> CIImage {
        let backdrop: CIImage? = fillBorders ? candidateCI.clampedToExtent().cropped(to: extent) : nil

        let transformed: CIImage
        switch warp {
        case .identity:
            return candidateCI.cropped(to: extent)

        case .affine(let transform):
            if fillBorders {
                return candidateCI
                    .clampedToExtent()
                    .transformed(by: transform)
                    .cropped(to: extent)
            } else {
                transformed = candidateCI.transformed(by: transform)
            }

        case .perspective(_, let bl, let br, let tr, let tl):
            if let filter = CIFilter(name: "CIPerspectiveTransform") {
                filter.setValue(candidateCI, forKey: kCIInputImageKey)
                filter.setValue(CIVector(x: tl.x, y: tl.y), forKey: "inputTopLeft")
                filter.setValue(CIVector(x: tr.x, y: tr.y), forKey: "inputTopRight")
                filter.setValue(CIVector(x: br.x, y: br.y), forKey: "inputBottomRight")
                filter.setValue(CIVector(x: bl.x, y: bl.y), forKey: "inputBottomLeft")
                transformed = filter.outputImage ?? candidateCI
            } else {
                transformed = candidateCI
            }
        }

        if let bg = backdrop {
            return transformed.composited(over: bg).cropped(to: extent)
        }
        return transformed.cropped(to: extent)
    }

    // MARK: 96x96 Zero-Mean Normalized Cross-Correlation (ZNCC) Photometric Verifier

    static let verifyGridDim = 96

    static func extractVerificationGrid(
        from image: CIImage,
        sourceExtent: CGRect,
        ciContext: CIContext,
        colorSpace: CGColorSpace
    ) -> [Float] {
        let dim = verifyGridDim
        let sx = CGFloat(dim) / max(1.0, sourceExtent.width)
        let sy = CGFloat(dim) / max(1.0, sourceExtent.height)
        let smallExtent = CGRect(x: 0, y: 0, width: dim, height: dim)
        let scaled = image
            .transformed(by: CGAffineTransform(translationX: -sourceExtent.origin.x, y: -sourceExtent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: smallExtent)

        guard let smallCG = ciContext.createCGImage(
            scaled,
            from: smallExtent,
            format: .RGBA8,
            colorSpace: colorSpace
        ) else {
            return [Float](repeating: 0, count: dim * dim)
        }

        var rgba = [UInt8](repeating: 0, count: dim * dim * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        rgba.withUnsafeMutableBytes { rawPtr in
            if let base = rawPtr.baseAddress,
               let ctx = CGContext(
                data: base,
                width: dim,
                height: dim,
                bitsPerComponent: 8,
                bytesPerRow: dim * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
               ) {
                ctx.interpolationQuality = .medium
                ctx.draw(smallCG, in: smallExtent)
            }
        }

        var luma = [Float](repeating: 0, count: dim * dim)
        for i in 0..<(dim * dim) {
            let b = i * 4
            luma[i] = (0.2126 * Float(rgba[b]) + 0.7152 * Float(rgba[b + 1]) + 0.0722 * Float(rgba[b + 2])) / 255.0
        }
        return luma
    }

    static func scoreCandidateWarp(
        _ warp: CandidateWarp,
        candidateCI: CIImage,
        refExtent: CGRect,
        referenceLuma: [Float],
        ciContext: CIContext,
        colorSpace: CGColorSpace
    ) -> Float {
        let warpedCI = applyWarp(warp, to: candidateCI, extent: refExtent, fillBorders: true)
        let candidateLuma = extractVerificationGrid(
            from: warpedCI,
            sourceExtent: refExtent,
            ciContext: ciContext,
            colorSpace: colorSpace
        )

        let dim = verifyGridDim
        guard candidateLuma.count == dim * dim, referenceLuma.count == dim * dim else {
            return -1.0
        }

        // Compare central [14% .. 86%] interior window using ZNCC + gradient correlation (invariant to leather darkening!)
        let margin = 13
        var count = 0
        var sumC: Float = 0
        var sumR: Float = 0

        for y in margin..<(dim - margin) {
            let row = y * dim
            for x in margin..<(dim - margin) {
                let idx = row + x
                sumC += candidateLuma[idx]
                sumR += referenceLuma[idx]
                count += 1
            }
        }
        guard count > 16 else { return -1.0 }
        let meanC = sumC / Float(count)
        let meanR = sumR / Float(count)

        var num: Float = 0
        var denC: Float = 0
        var denR: Float = 0
        var gradDiffSum: Float = 0

        for y in margin..<(dim - margin) {
            let row = y * dim
            for x in margin..<(dim - margin) {
                let idx = row + x
                let dc = candidateLuma[idx] - meanC
                let dr = referenceLuma[idx] - meanR
                num += dc * dr
                denC += dc * dc
                denR += dr * dr

                let gxC = candidateLuma[idx + 1] - candidateLuma[idx - 1]
                let gyC = candidateLuma[idx + dim] - candidateLuma[idx - dim]
                let gxR = referenceLuma[idx + 1] - referenceLuma[idx - 1]
                let gyR = referenceLuma[idx + dim] - referenceLuma[idx - dim]
                gradDiffSum += abs(gxC - gxR) + abs(gyC - gyR)
            }
        }

        let zncc: Float
        let denom = sqrtf(denC * denR)
        if denom > 1e-6 {
            zncc = num / denom
        } else {
            zncc = 0.0
        }

        let meanGradError = gradDiffSum / Float(count)
        return zncc - 0.85 * meanGradError
    }

    // MARK: Pure-CPU Sub-Pixel Gradient Cross-Correlation Fallback (Headless CI Safety)

    static func estimateSubpixelGradientTranslation(
        candidateCG: CGImage,
        referenceCG: CGImage,
        colorSpace: CGColorSpace
    ) -> (dx: CGFloat, dy: CGFloat)? {
        let gridW = 128
        let gridH = 128
        guard let candLuma = downsampleLuminance(cgImage: candidateCG, width: gridW, height: gridH, colorSpace: colorSpace),
              let refLuma = downsampleLuminance(cgImage: referenceCG, width: gridW, height: gridH, colorSpace: colorSpace) else {
            return nil
        }

        func gradientMag(_ img: [Float]) -> [Float] {
            var mag = [Float](repeating: 0, count: gridW * gridH)
            for y in 1..<(gridH - 1) {
                let row = y * gridW
                for x in 1..<(gridW - 1) {
                    let gx = img[row + x + 1] - img[row + x - 1]
                    let gy = img[row + gridW + x] - img[row - gridW + x]
                    mag[row + x] = sqrtf(gx * gx + gy * gy)
                }
            }
            return mag
        }

        let gCand = gradientMag(candLuma)
        let gRef = gradientMag(refLuma)
        let maxShift = 18
        let margin = 22

        func correlationAt(sx: Int, sy: Int) -> Float {
            var dot: Float = 0
            for y in margin..<(gridH - margin) {
                let rRow = y * gridW
                let cRow = (y - sy) * gridW
                for x in margin..<(gridW - margin) {
                    dot += gRef[rRow + x] * gCand[cRow + (x - sx)]
                }
            }
            return dot
        }

        var bestSx = 0
        var bestSy = 0
        var bestVal: Float = -Float.greatestFiniteMagnitude

        // Coarse step-2 search followed by local +/-2 refinement
        for sy in stride(from: -maxShift, through: maxShift, by: 2) {
            for sx in stride(from: -maxShift, through: maxShift, by: 2) {
                let v = correlationAt(sx: sx, sy: sy)
                if v > bestVal {
                    bestVal = v
                    bestSx = sx
                    bestSy = sy
                }
            }
        }

        let anchorX = bestSx
        let anchorY = bestSy
        for sy in max(-maxShift, anchorY - 2)...min(maxShift, anchorY + 2) {
            for sx in max(-maxShift, anchorX - 2)...min(maxShift, anchorX + 2) {
                let v = correlationAt(sx: sx, sy: sy)
                if v > bestVal {
                    bestVal = v
                    bestSx = sx
                    bestSy = sy
                }
            }
        }

        // Parabolic 1D sub-pixel peak interpolation
        var subX = Float(bestSx)
        if abs(bestSx) < maxShift {
            let left = correlationAt(sx: bestSx - 1, sy: bestSy)
            let right = correlationAt(sx: bestSx + 1, sy: bestSy)
            let denom = 2.0 * (2.0 * bestVal - left - right)
            if abs(denom) > 1e-6 {
                subX += min(max((right - left) / denom, -0.5), 0.5)
            }
        }

        var subY = Float(bestSy)
        if abs(bestSy) < maxShift {
            let up = correlationAt(sx: bestSx, sy: bestSy - 1)
            let down = correlationAt(sx: bestSx, sy: bestSy + 1)
            let denom = 2.0 * (2.0 * bestVal - up - down)
            if abs(denom) > 1e-6 {
                subY += min(max((down - up) / denom, -0.5), 0.5)
            }
        }

        // Convert top-down bitmap shift (subX, subY) into CoreImage bottom-up CGAffineTransform (dx, -dy)
        let scaleX = CGFloat(referenceCG.width) / CGFloat(gridW)
        let scaleY = CGFloat(referenceCG.height) / CGFloat(gridH)
        let dxPx = CGFloat(subX) * scaleX
        let dyPx = -CGFloat(subY) * scaleY

        if abs(dxPx) < 0.05 && abs(dyPx) < 0.05 {
            return nil
        }
        return (dxPx, dyPx)
    }

    static func downsampleLuminance(
        cgImage: CGImage,
        width: Int,
        height: Int,
        colorSpace: CGColorSpace
    ) -> [Float]? {
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ok = rgba.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        var out = [Float](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            let b = i * 4
            out[i] = (0.2126 * Float(rgba[b]) + 0.7152 * Float(rgba[b + 1]) + 0.0722 * Float(rgba[b + 2])) / 255.0
        }
        return out
    }

    static func computeCenterKinematics(
        for warp: CandidateWarp,
        width: CGFloat,
        height: CGFloat
    ) -> (dx: Float, dy: Float, rotationRad: Float) {
        let cx = width * 0.5
        let cy = height * 0.5

        switch warp {
        case .identity:
            return (0.0, 0.0, 0.0)

        case .affine(let t):
            let mapped = CGPoint(x: cx, y: cy).applying(t)
            let east = CGPoint(x: cx + 1.0, y: cy).applying(t)
            let dx = Float(mapped.x - cx)
            let dy = Float(mapped.y - cy)
            let rot = Float(atan2(east.y - mapped.y, east.x - mapped.x))
            return (dx, dy, rot)

        case .perspective(let m, _, _, _, _):
            guard let mapped = projectPoint(m, x: Float(cx), y: Float(cy)),
                  let east = projectPoint(m, x: Float(cx) + 1.0, y: Float(cy)) else {
                return (0.0, 0.0, 0.0)
            }
            let dx = Float(mapped.x - cx)
            let dy = Float(mapped.y - cy)
            let rot = Float(atan2(east.y - mapped.y, east.x - mapped.x))
            return (dx, dy, rot)
        }
    }

    static func writePNG(cgImage: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw PatinaAlignmentError.pngWriteFailed(url)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw PatinaAlignmentError.pngWriteFailed(url)
        }
    }
}
