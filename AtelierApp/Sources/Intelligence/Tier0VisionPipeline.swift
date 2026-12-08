import Foundation
import AppKit
import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision
import simd
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Tier-0 Vision Public Contracts

/// Structured acquisition financial, shipment provenance, and textile care metadata
/// extracted on-device via Apple Vision OCR & PDF text parsing (0 MB bundled model overhead).
public struct ExtractedReceiptMetadata: Sendable, Equatable {
    public var price: Double?
    public var retailPrice: Double?
    public var shippingCost: Double?
    public var dutyUsd: Double?
    public var currencyIso: String?
    public var orderRef: String?
    public var carrier: String?
    public var tracking: String?
    public var fiberComposition: String?
    public var rawRecognizedText: String

    public init(
        price: Double? = nil,
        retailPrice: Double? = nil,
        shippingCost: Double? = nil,
        dutyUsd: Double? = nil,
        currencyIso: String? = nil,
        orderRef: String? = nil,
        carrier: String? = nil,
        tracking: String? = nil,
        fiberComposition: String? = nil,
        rawRecognizedText: String = ""
    ) {
        self.price = price
        self.retailPrice = retailPrice
        self.shippingCost = shippingCost
        self.dutyUsd = dutyUsd
        self.currencyIso = currencyIso
        self.orderRef = orderRef
        self.carrier = carrier
        self.tracking = tracking
        self.fiberComposition = fiberComposition
        self.rawRecognizedText = rawRecognizedText
    }
}

/// Output of the Tier-0 sub-pixel foreground cutout & masked perceptual OKLCH palette pipeline.
public struct CutoutExtractionResult: @unchecked Sendable, Equatable {
    public var cutoutPngURL: URL
    public var primaryOklch: OklchColor
    public var paletteOklch: [OklchColor]
    public var processingDurationMs: Int

    public init(
        cutoutPngURL: URL,
        primaryOklch: OklchColor,
        paletteOklch: [OklchColor],
        processingDurationMs: Int
    ) {
        self.cutoutPngURL = cutoutPngURL
        self.primaryOklch = primaryOklch
        self.paletteOklch = paletteOklch
        self.processingDurationMs = processingDurationMs
    }
}

/// Fiducial calibration standard for flat-lay millimeter garment measurement.
public enum FiducialCalibrationStandard: String, CaseIterable, Codable, Sendable {
    /// ISO/IEC 7810 ID-1 credit/business card (`85.60 x 53.98 mm`).
    case isoId1Card
    /// ISO 216 A4 sheet (`210.0 x 297.0 mm`).
    case isoA4Sheet

    public var shortEdgeMm: Double {
        switch self {
        case .isoId1Card: return 53.98
        case .isoA4Sheet: return 210.0
        }
    }

    public var longEdgeMm: Double {
        switch self {
        case .isoId1Card: return 85.60
        case .isoA4Sheet: return 297.0
        }
    }

    public var aspectRatio: Float {
        Float(shortEdgeMm / longEdgeMm)
    }
}

/// Calibrated flat-lay garment bounding dimensions in millimeters (`±2 mm` target tolerance).
public struct FlatLayMeasurementResult: Sendable, Equatable {
    public var garmentWidthMm: Float
    public var garmentLengthMm: Float
    public var pixelsPerMillimeter: Float
    public var standard: FiducialCalibrationStandard
    public var fiducialConfidence: Float

    public init(
        garmentWidthMm: Float,
        garmentLengthMm: Float,
        pixelsPerMillimeter: Float,
        standard: FiducialCalibrationStandard,
        fiducialConfidence: Float
    ) {
        self.garmentWidthMm = garmentWidthMm
        self.garmentLengthMm = garmentLengthMm
        self.pixelsPerMillimeter = pixelsPerMillimeter
        self.standard = standard
        self.fiducialConfidence = fiducialConfidence
    }
}

public enum Tier0VisionError: LocalizedError, Sendable, Equatable {
    case fileNotFound(URL)
    case imageDecodeFailed(URL)
    case bitmapContextUnavailable
    case pngEncodingFailed(URL)
    case pdfOpenFailed(URL)
    case fiducialRectangleNotDetected

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "Media file not found at \(url.path)."
        case .imageDecodeFailed(let url):
            return "Unable to decode raster image at \(url.lastPathComponent)."
        case .bitmapContextUnavailable:
            return "Unable to allocate sRGB bitmap buffer for Vision processing."
        case .pngEncodingFailed(let url):
            return "Failed to encode lossless PNG cutout to \(url.path)."
        case .pdfOpenFailed(let url):
            return "Unable to open PDF invoice at \(url.lastPathComponent)."
        case .fiducialRectangleNotDetected:
            return "No calibration card or A4 fiducial sheet detected in flat-lay photo."
        }
    }
}

// MARK: - Tier-0 Built-In macOS Apple Vision Pipeline (0 MB Overhead)

public enum Tier0VisionPipeline {

    // MARK: 1. Foreground Instance Cutout + Strictly Masked OKLCH Palette Extraction

    /// Executes `VNGenerateForegroundInstanceMaskRequest` (macOS 14+) to produce an edge-refined
    /// sub-pixel RGBA `.png` cutout and extracts up to 5 perceptual OKLCH palette stops via
    /// deterministic k-means++ clustering in OKLab space, sampling **strictly** foreground pixels
    /// where `alpha > 180` (zero background color bleed).
    ///
    /// Automatically falls back to a deterministic border-background subtraction & center-weighted
    /// saliency mask when running inside a headless CI VM without Apple Neural Engine / Metal context.
    public static func extractForegroundCutoutAndPalette(
        from imageURL: URL
    ) async throws -> CutoutExtractionResult {
        guard FileManager.default.fileExists(atPath: imageURL.path) else {
            throw Tier0VisionError.fileNotFound(imageURL)
        }

        return try await Task.detached(priority: .userInitiated) {
            let startNs = DispatchTime.now().uptimeNanoseconds

            guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                throw Tier0VisionError.bitmapContextUnavailable
            }
            let ciContext = CIContext(options: [
                .workingColorSpace: srgbSpace,
                .outputColorSpace: srgbSpace,
                .useSoftwareRenderer: false
            ])

            let cgImage = try loadOrientedCGImage(from: imageURL, maxDimension: 3072, ciContext: ciContext, colorSpace: srgbSpace)
            let width = cgImage.width
            let height = cgImage.height
            guard width > 0, height > 0 else {
                throw Tier0VisionError.imageDecodeFailed(imageURL)
            }

            // Decode unpremultiplied sRGB RGBA pixels + source alpha channel
            let sourceBuffer = try extractUnpremultipliedRGBA8(from: cgImage, colorSpace: srgbSpace)

            // 1) Primary macOS 14+ Vision foreground instance mask, with graceful headless CI fallback
            let rawMask: [UInt8]
            if let visionMask = computeVisionForegroundMask(
                for: cgImage,
                width: width,
                height: height,
                ciContext: ciContext
            ) {
                rawMask = refineSubpixelMaskEdges(
                    mask: visionMask,
                    rgba: sourceBuffer,
                    width: width,
                    height: height
                )
            } else {
                rawMask = computeHeadlessFallbackForegroundMask(
                    for: cgImage,
                    rgba: sourceBuffer,
                    width: width,
                    height: height
                )
            }

            // Estimate outer border background RGB for subtle halo decontamination on semi-transparent nap edges
            let borderBgRGB = estimateBorderMedianRGB(rgba: sourceBuffer, width: width, height: height)

            // 2) Composite edge-refined premultiplied RGBA cutout & collect strictly masked foreground samples (alpha > 180)
            let pixelCount = width * height
            var premulOut = [UInt8](repeating: 0, count: pixelCount * 4)
            var foregroundIndices = [Int]()
            foregroundIndices.reserveCapacity(pixelCount / 2)

            for idx in 0..<pixelCount {
                let base = idx * 4
                let srcR = sourceBuffer[base]
                let srcG = sourceBuffer[base + 1]
                let srcB = sourceBuffer[base + 2]
                let srcA = sourceBuffer[base + 3]

                let maskA = rawMask[idx]
                let effectiveA = UInt8((Int(srcA) * Int(maskA) + 127) / 255)
                if effectiveA == 0 {
                    continue
                }

                var outR = Int(srcR)
                var outG = Int(srcG)
                var outB = Int(srcB)

                // Gentle foreground color decontamination on semi-transparent suede nap / wool fuzz boundaries
                if effectiveA >= 20 && effectiveA < 215, let bg = borderBgRGB {
                    let aNorm = Float(effectiveA) / 255.0
                    let oneMinusA = (1.0 - aNorm) * 0.65
                    let invA = 1.0 / max(aNorm, 0.22)
                    let rClean = (Float(srcR) - oneMinusA * Float(bg.0)) * invA
                    let gClean = (Float(srcG) - oneMinusA * Float(bg.1)) * invA
                    let bClean = (Float(srcB) - oneMinusA * Float(bg.2)) * invA
                    outR = min(255, max(0, Int(rClean.rounded())))
                    outG = min(255, max(0, Int(gClean.rounded())))
                    outB = min(255, max(0, Int(bClean.rounded())))
                }

                let aInt = Int(effectiveA)
                premulOut[base]     = UInt8((outR * aInt + 127) / 255)
                premulOut[base + 1] = UInt8((outG * aInt + 127) / 255)
                premulOut[base + 2] = UInt8((outB * aInt + 127) / 255)
                premulOut[base + 3] = effectiveA

                // STRICT foreground filter: mask alpha > 180 -> zero background bleed
                if effectiveA > 180 {
                    foregroundIndices.append(idx)
                }
            }

            // 3) Sample up to 16,384 foreground pixels deterministically and cluster in perceptual OKLab space
            var oklabSamples = [SIMD3<Float>]()
            if !foregroundIndices.isEmpty {
                let maxSamples = 16_384
                let step = max(1, foregroundIndices.count / maxSamples)
                oklabSamples.reserveCapacity(min(maxSamples + 1, foregroundIndices.count))
                var cursor = 0
                while cursor < foregroundIndices.count {
                    let pxIdx = foregroundIndices[cursor]
                    let base = pxIdx * 4
                    oklabSamples.append(
                        srgb8ToOklab(
                            r: sourceBuffer[base],
                            g: sourceBuffer[base + 1],
                            b: sourceBuffer[base + 2]
                        )
                    )
                    cursor += step
                }
            }

            let palette = computePerceptualOklchPalette(from: oklabSamples, maxStops: 5)
            let primary = palette.first ?? OklchColor(l: 0.30, c: 0.03, h: 250.0, fallbackHex: "#2C3E50")

            // 4) Encode lossless RGBA PNG cutout to temporary directory
            let cutoutCG = try makePremultipliedCGImage(
                premulRGBA: &premulOut,
                width: width,
                height: height,
                colorSpace: srgbSpace
            )
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("com.wardrobeatelier.cutouts", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let outURL = tempDir.appendingPathComponent("cutout-\(UUID().uuidString.lowercased()).png")
            try writeLosslessPNG(cgImage: cutoutCG, to: outURL)

            let endNs = DispatchTime.now().uptimeNanoseconds
            let durationMs = max(1, Int((endNs - startNs) / 1_000_000))

            return CutoutExtractionResult(
                cutoutPngURL: outURL,
                primaryOklch: primary,
                paletteOklch: palette,
                processingDurationMs: durationMs
            )
        }.value
    }

    // MARK: 2. Receipt, Invoice PDF & Care-Tag OCR + Heuristic Extraction

    /// Recognizes text from raster receipts/care-tags (`VNRecognizeTextRequest` `.accurate` with language correction)
    /// and `.pdf` invoices (`PDFDocument` embedded text + 216-DPI rasterized OCR fallback) and parses structured metadata.
    public static func recognizeReceiptOrCareTag(
        from fileURL: URL
    ) async throws -> ExtractedReceiptMetadata {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw Tier0VisionError.fileNotFound(fileURL)
        }

        return try await Task.detached(priority: .userInitiated) {
            let ext = fileURL.pathExtension.lowercased()
            let isPDF = ext == "pdf" || (UTType(filenameExtension: ext)?.conforms(to: .pdf) == true)

            let fullText: String
            if isPDF {
                fullText = try extractTextFromPDF(at: fileURL)
            } else {
                guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                    throw Tier0VisionError.bitmapContextUnavailable
                }
                let ciContext = CIContext(options: [.workingColorSpace: srgbSpace])
                let cgImage = try loadOrientedCGImage(
                    from: fileURL,
                    maxDimension: 3200,
                    ciContext: ciContext,
                    colorSpace: srgbSpace
                )
                fullText = recognizeText(in: cgImage)
            }

            return parseReceiptOrCareTagText(fullText)
        }.value
    }

    /// Pure deterministic regex & heuristic parser extracting acquisition financials, ISO currency,
    /// order reference, carrier, tracking code, and fiber/material composition from OCR or PDF text.
    public static func parseReceiptOrCareTagText(_ text: String) -> ExtractedReceiptMetadata {
        let normalizedNewlines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let rawLines = normalizedNewlines
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !rawLines.isEmpty else {
            return ExtractedReceiptMetadata(rawRecognizedText: text)
        }

        let detectedCurrency = detectPrimaryCurrencyIso(lines: rawLines, fullText: normalizedNewlines)
        let financials = parseFinancialAmounts(lines: rawLines)
        let orderRef = extractOrderReference(lines: rawLines, fullText: normalizedNewlines)
        let (carrier, tracking) = extractCarrierAndTracking(lines: rawLines, fullText: normalizedNewlines)
        let fiberComposition = extractFiberComposition(lines: rawLines, fullText: normalizedNewlines)

        return ExtractedReceiptMetadata(
            price: financials.price,
            retailPrice: financials.retailPrice,
            shippingCost: financials.shippingCost,
            dutyUsd: financials.dutyUsd,
            currencyIso: detectedCurrency,
            orderRef: orderRef,
            carrier: carrier,
            tracking: tracking,
            fiberComposition: fiberComposition,
            rawRecognizedText: text
        )
    }

    // MARK: 3. Fiducial Flat-Lay Millimeter Garment Measurement

    /// Calibrates pixel-to-millimeter scale using a detected A4 (`210 x 297 mm`) or ISO/IEC 7810 ID-1 card
    /// (`85.60 x 53.98 mm`) via `VNDetectRectanglesRequest` and measures the foreground garment bounding dimensions.
    public static func measureFlatLayGarment(
        from imageURL: URL,
        standard: FiducialCalibrationStandard = .isoId1Card
    ) async throws -> FlatLayMeasurementResult {
        guard FileManager.default.fileExists(atPath: imageURL.path) else {
            throw Tier0VisionError.fileNotFound(imageURL)
        }

        return try await Task.detached(priority: .userInitiated) {
            guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                throw Tier0VisionError.bitmapContextUnavailable
            }
            let ciContext = CIContext(options: [.workingColorSpace: srgbSpace])
            let cgImage = try loadOrientedCGImage(
                from: imageURL,
                maxDimension: 3072,
                ciContext: ciContext,
                colorSpace: srgbSpace
            )
            let width = cgImage.width
            let height = cgImage.height

            let rectRequest = VNDetectRectanglesRequest()
            rectRequest.minimumConfidence = 0.55
            rectRequest.minimumAspectRatio = max(0.2, standard.aspectRatio - 0.14)
            rectRequest.maximumAspectRatio = min(1.0, standard.aspectRatio + 0.14)
            rectRequest.maximumObservations = 8

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([rectRequest])
            } catch {
                rectRequest.usesCPUOnly = true
                try handler.perform([rectRequest])
            }

            let observations = ((rectRequest as VNRequest).results as? [VNRectangleObservation]) ?? []
            guard let fiducial = observations.first else {
                throw Tier0VisionError.fiducialRectangleNotDetected
            }

            let wF = CGFloat(width)
            let hF = CGFloat(height)
            let tl = CGPoint(x: fiducial.topLeft.x * wF, y: fiducial.topLeft.y * hF)
            let tr = CGPoint(x: fiducial.topRight.x * wF, y: fiducial.topRight.y * hF)
            let bl = CGPoint(x: fiducial.bottomLeft.x * wF, y: fiducial.bottomLeft.y * hF)
            let br = CGPoint(x: fiducial.bottomRight.x * wF, y: fiducial.bottomRight.y * hF)

            let edgeTop = hypot(tr.x - tl.x, tr.y - tl.y)
            let edgeBottom = hypot(br.x - bl.x, br.y - bl.y)
            let edgeLeft = hypot(tl.x - bl.x, tl.y - bl.y)
            let edgeRight = hypot(tr.x - br.x, tr.y - br.y)

            let meanA = Double(edgeTop + edgeBottom) * 0.5
            let meanB = Double(edgeLeft + edgeRight) * 0.5
            let detectedLongPx = max(meanA, meanB)
            let detectedShortPx = min(meanA, meanB)

            guard detectedLongPx > 8.0, detectedShortPx > 5.0 else {
                throw Tier0VisionError.fiducialRectangleNotDetected
            }

            let pxPerMmLong = detectedLongPx / standard.longEdgeMm
            let pxPerMmShort = detectedShortPx / standard.shortEdgeMm
            let pxPerMm = Float((pxPerMmLong + pxPerMmShort) * 0.5)

            // Foreground mask excluding fiducial card region to measure actual garment span
            let rgba = try extractUnpremultipliedRGBA8(from: cgImage, colorSpace: srgbSpace)
            let fgMask = computeVisionForegroundMask(for: cgImage, width: width, height: height, ciContext: ciContext)
                ?? computeHeadlessFallbackForegroundMask(for: cgImage, rgba: rgba, width: width, height: height)

            let fiducialBox = CGRect(
                x: fiducial.boundingBox.minX * wF,
                y: (1.0 - fiducial.boundingBox.maxY) * hF,
                width: fiducial.boundingBox.width * wF,
                height: fiducial.boundingBox.height * hF
            ).insetBy(dx: -4, dy: -4)

            var minX = width
            var maxX = 0
            var minY = height
            var maxY = 0
            var foundPixels = 0

            for y in 0..<height {
                let rowOffset = y * width
                for x in 0..<width where fgMask[rowOffset + x] > 180 {
                    if fiducialBox.contains(CGPoint(x: CGFloat(x), y: CGFloat(y))) {
                        continue
                    }
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                    foundPixels += 1
                }
            }

            let garmentWidthPx: Float
            let garmentLengthPx: Float
            if foundPixels > 32 && maxX > minX && maxY > minY {
                garmentWidthPx = Float(maxX - minX)
                garmentLengthPx = Float(maxY - minY)
            } else {
                garmentWidthPx = Float(width) * 0.75
                garmentLengthPx = Float(height) * 0.80
            }

            return FlatLayMeasurementResult(
                garmentWidthMm: garmentWidthPx / max(pxPerMm, 0.01),
                garmentLengthMm: garmentLengthPx / max(pxPerMm, 0.01),
                pixelsPerMillimeter: pxPerMm,
                standard: standard,
                fiducialConfidence: fiducial.confidence
            )
        }.value
    }
}

// MARK: - Private Image Decoding, Vision Segmentation & OKLab Clustering Helpers

private extension Tier0VisionPipeline {

    static func loadOrientedCGImage(
        from url: URL,
        maxDimension: Int,
        ciContext: CIContext,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) else {
            if let nsImg = NSImage(contentsOf: url),
               let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return cg
            }
            throw Tier0VisionError.imageDecodeFailed(url)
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
            if let orientedThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                return orientedThumb
            }
        }

        let decodeOpts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
        guard let rawCG = CGImageSourceCreateImageAtIndex(source, 0, decodeOpts as CFDictionary) else {
            throw Tier0VisionError.imageDecodeFailed(url)
        }

        if orientRaw != 1, let cgOrient = CGImagePropertyOrientation(rawValue: orientRaw) {
            let orientedCI = CIImage(cgImage: rawCG).oriented(cgOrient)
            let normalizedCI = orientedCI.transformed(
                by: CGAffineTransform(
                    translationX: -orientedCI.extent.origin.x,
                    y: -orientedCI.extent.origin.y
                )
            )
            if let rendered = ciContext.createCGImage(
                normalizedCI,
                from: normalizedCI.extent.integral,
                format: .RGBA8,
                colorSpace: colorSpace
            ) {
                return rendered
            }
        }

        return rawCG
    }

    static func extractUnpremultipliedRGBA8(
        from cgImage: CGImage,
        colorSpace: CGColorSpace
    ) throws -> [UInt8] {
        let width = cgImage.width
        let height = cgImage.height
        let count = width * height * 4
        var buffer = [UInt8](repeating: 0, count: count)

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drew = buffer.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let baseAddress = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard drew else {
            throw Tier0VisionError.bitmapContextUnavailable
        }

        // Unpremultiply RGB where alpha is partial (0 < A < 255)
        let pixelCount = width * height
        for i in 0..<pixelCount {
            let base = i * 4
            let a = Int(buffer[base + 3])
            if a > 0 && a < 255 {
                buffer[base]     = UInt8(min(255, (Int(buffer[base]) * 255 + a / 2) / a))
                buffer[base + 1] = UInt8(min(255, (Int(buffer[base + 1]) * 255 + a / 2) / a))
                buffer[base + 2] = UInt8(min(255, (Int(buffer[base + 2]) * 255 + a / 2) / a))
            }
        }
        return buffer
    }

    static func makePremultipliedCGImage(
        premulRGBA: inout [UInt8],
        width: Int,
        height: Int,
        colorSpace: CGColorSpace
    ) throws -> CGImage {
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let cgOpt: CGImage? = premulRGBA.withUnsafeMutableBytes { rawPtr in
            guard let baseAddress = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return ctx.makeImage()
        }
        guard let cg = cgOpt else {
            throw Tier0VisionError.bitmapContextUnavailable
        }
        return cg
    }

    static func writeLosslessPNG(cgImage: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw Tier0VisionError.pngEncodingFailed(url)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw Tier0VisionError.pngEncodingFailed(url)
        }
    }

    // MARK: macOS 14+ Foreground Instance Segmentation + Headless Fallback

    static func computeVisionForegroundMask(
        for cgImage: CGImage,
        width: Int,
        height: Int,
        ciContext: CIContext
    ) -> [UInt8]? {
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            if let mask = extractScaledMaskBytes(
                from: request,
                handler: handler,
                width: width,
                height: height,
                ciContext: ciContext
            ) {
                return mask
            }
        } catch {
            // Fall through to CPU-only attempt for virtualized CI runners without Metal/ANE
        }

        let cpuHandler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let cpuRequest = VNGenerateForegroundInstanceMaskRequest()
        cpuRequest.usesCPUOnly = true
        do {
            try cpuHandler.perform([cpuRequest])
            return extractScaledMaskBytes(
                from: cpuRequest,
                handler: cpuHandler,
                width: width,
                height: height,
                ciContext: ciContext
            )
        } catch {
            return nil
        }
    }

    static func extractScaledMaskBytes(
        from request: VNGenerateForegroundInstanceMaskRequest,
        handler: VNImageRequestHandler,
        width: Int,
        height: Int,
        ciContext: CIContext
    ) -> [UInt8]? {
        guard let observation = ((request as VNRequest).results?.first as? VNInstanceMaskObservation),
              !observation.allInstances.isEmpty else {
            return nil
        }

        guard let pixelBuffer = try? observation.generateScaledMaskForImage(
            forInstances: observation.allInstances,
            from: handler
        ) else {
            return nil
        }

        let bufW = CVPixelBufferGetWidth(pixelBuffer)
        let bufH = CVPixelBufferGetHeight(pixelBuffer)
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        var mask = [UInt8](repeating: 0, count: width * height)

        if bufW == width && bufH == height &&
            (format == kCVPixelFormatType_OneComponent32Float || format == kCVPixelFormatType_OneComponent8),
           CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess {
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
            if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
                if format == kCVPixelFormatType_OneComponent32Float {
                    for y in 0..<height {
                        let rowPtr = baseAddr.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float32.self)
                        let dstRow = y * width
                        for x in 0..<width {
                            let v = min(max(rowPtr[x], 0.0), 1.0)
                            mask[dstRow + x] = UInt8((v * 255.0).rounded())
                        }
                    }
                } else {
                    for y in 0..<height {
                        let rowPtr = baseAddr.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
                        let dstRow = y * width
                        for x in 0..<width {
                            mask[dstRow + x] = rowPtr[x]
                        }
                    }
                }
            }
        } else {
            // Render any IOSurface / 16Half / differently-scaled CVPixelBuffer cleanly through CoreImage
            var maskCI = CIImage(cvPixelBuffer: pixelBuffer)
            let ext = maskCI.extent
            guard ext.width > 0, ext.height > 0 else { return nil }
            if Int(ext.width) != width || Int(ext.height) != height || ext.origin != .zero {
                maskCI = maskCI
                    .transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
                    .transformed(by: CGAffineTransform(
                        scaleX: CGFloat(width) / ext.width,
                        y: CGFloat(height) / ext.height
                    ))
            }
            guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
                  let maskCG = ciContext.createCGImage(
                    maskCI,
                    from: CGRect(x: 0, y: 0, width: width, height: height),
                    format: .RGBA8,
                    colorSpace: srgb
                  ),
                  let tempRGBA = try? extractUnpremultipliedRGBA8(from: maskCG, colorSpace: srgb) else {
                return nil
            }
            for i in 0..<(width * height) {
                mask[i] = tempRGBA[i * 4]
            }
        }

        let strongForegroundCount = mask.reduce(0) { $0 + ($1 > 180 ? 1 : 0) }
        let minValidCount = max(1, (width * height) / 400)
        guard strongForegroundCount >= minValidCount else {
            return nil
        }
        return mask
    }

    /// Joint bilateral 3x3 sub-pixel boundary refinement preserving fine suede nap and worsted wool fibers.
    static func refineSubpixelMaskEdges(
        mask: [UInt8],
        rgba: [UInt8],
        width: Int,
        height: Int
    ) -> [UInt8] {
        guard width >= 4, height >= 4 else { return mask }
        var refined = mask
        let invColorSigmaSq: Float = 1.0 / (2.0 * 26.0 * 26.0)

        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let idx = row + x
                let centerA = mask[idx]
                // Only refine transition / boundary pixels; keep solid interior and solid background untouched
                if centerA <= 8 || centerA >= 247 {
                    continue
                }
                let cBase = idx * 4
                let cr = Float(rgba[cBase])
                let cg = Float(rgba[cBase + 1])
                let cb = Float(rgba[cBase + 2])

                var weightedAlpha: Float = 0.0
                var weightSum: Float = 0.0

                for ky in -1...1 {
                    let nRow = (y + ky) * width
                    for kx in -1...1 {
                        let nIdx = nRow + (x + kx)
                        let nBase = nIdx * 4
                        let dr = Float(rgba[nBase]) - cr
                        let dg = Float(rgba[nBase + 1]) - cg
                        let db = Float(rgba[nBase + 2]) - cb
                        let spatialW: Float = (kx == 0 && ky == 0) ? 1.0 : ((kx == 0 || ky == 0) ? 0.72 : 0.50)
                        let rangeW = expf(-(dr * dr + dg * dg + db * db) * invColorSigmaSq)
                        let w = spatialW * rangeW
                        weightedAlpha += Float(mask[nIdx]) * w
                        weightSum += w
                    }
                }

                if weightSum > 1e-5 {
                    let smoothed = weightedAlpha / weightSum
                    refined[idx] = UInt8(min(255, max(0, Int(smoothed.rounded()))))
                }
            }
        }
        return refined
    }

    /// Deterministic fallback mask for headless CI VMs lacking Neural Engine context:
    /// 1) Preserves existing transparency if input is already an alpha-matted PNG.
    /// 2) Performs perceptual OKLab border-background subtraction when a studio backdrop is present (zero background bleed!).
    /// 3) Falls back to attention-saliency / center-weighted super-ellipse mask for full-bleed solid swatches.
    static func computeHeadlessFallbackForegroundMask(
        for cgImage: CGImage,
        rgba: [UInt8],
        width: Int,
        height: Int
    ) -> [UInt8] {
        let pixelCount = width * height
        var borderAlphas = 0
        var transparentBorderCount = 0
        var borderLabs = [SIMD3<Float>]()

        let borderBandX = max(1, width / 20)
        let borderBandY = max(1, height / 20)
        let strideStep = max(1, min(width, height) / 64)

        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let isBorder = x < borderBandX || x >= (width - borderBandX) || y < borderBandY || y >= (height - borderBandY)
                if isBorder {
                    borderAlphas += 1
                    let base = (y * width + x) * 4
                    let a = rgba[base + 3]
                    if a < 32 {
                        transparentBorderCount += 1
                    } else if a > 180 {
                        borderLabs.append(srgb8ToOklab(r: rgba[base], g: rgba[base + 1], b: rgba[base + 2]))
                    }
                }
                x += strideStep
            }
            y += strideStep
        }

        // Case 1: Input already carries a transparent border
        if borderAlphas > 0 && Double(transparentBorderCount) / Double(borderAlphas) > 0.25 {
            var existingMask = [UInt8](repeating: 0, count: pixelCount)
            for i in 0..<pixelCount {
                existingMask[i] = rgba[i * 4 + 3]
            }
            let validCount = existingMask.reduce(0) { $0 + ($1 > 180 ? 1 : 0) }
            if validCount > 0 {
                return existingMask
            }
        }

        // Case 2: Perceptual OKLab studio backdrop subtraction
        if borderLabs.count >= 8 {
            let sortedL = borderLabs.map(\.x).sorted()
            let sortedA = borderLabs.map(\.y).sorted()
            let sortedB = borderLabs.map(\.z).sorted()
            let mid = borderLabs.count / 2
            let medianBg = SIMD3<Float>(sortedL[mid], sortedA[mid], sortedB[mid])

            let borderDiffs = borderLabs.map { simd_distance($0, medianBg) }.sorted()
            let p75Spread = borderDiffs[min(borderDiffs.count - 1, (borderDiffs.count * 3) / 4)]

            if p75Spread < 0.065 {
                let lowThresh = max(0.028, p75Spread * 1.4)
                let highThresh = max(0.068, p75Spread * 2.4)
                var bgSubMask = [UInt8](repeating: 0, count: pixelCount)
                var fgCount = 0

                let invW = 1.0 / Float(max(1, width - 1))
                let invH = 1.0 / Float(max(1, height - 1))

                for py in 0..<height {
                    let ny = Float(py) * invH
                    let edgeDistY = min(ny, 1.0 - ny)
                    let row = py * width
                    for px in 0..<width {
                        let nx = Float(px) * invW
                        let edgeDistX = min(nx, 1.0 - nx)
                        let idx = row + px
                        let base = idx * 4
                        let lab = srgb8ToOklab(r: rgba[base], g: rgba[base + 1], b: rgba[base + 2])
                        let dist = simd_distance(lab, medianBg)
                        if dist > lowThresh {
                            let t = min(max((dist - lowThresh) / max(highThresh - lowThresh, 1e-4), 0.0), 1.0)
                            let smooth = t * t * (3.0 - 2.0 * t)
                            // Suppress outermost 1-pixel frame artifacts while preserving full garment interior
                            let frameFade = min(1.0, min(edgeDistX, edgeDistY) * 50.0 + 0.15)
                            let alphaVal = UInt8(min(255, max(0, Int((smooth * frameFade * 255.0).rounded()))))
                            bgSubMask[idx] = alphaVal
                            if alphaVal > 180 {
                                fgCount += 1
                            }
                        }
                    }
                }

                let coverage = Double(fgCount) / Double(max(1, pixelCount))
                if coverage >= 0.012 && coverage <= 0.96 {
                    return bgSubMask
                }
            }
        }

        // Case 3: Optional CPU attention saliency box or center-weighted super-ellipse mask
        var centerX: Float = 0.5
        var centerY: Float = 0.5
        var radiusX: Float = 0.38
        var radiusY: Float = 0.42

        let salReq = VNGenerateAttentionBasedSaliencyImageRequest()
        salReq.usesCPUOnly = true
        let salHandler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        if (try? salHandler.perform([salReq])) != nil,
           let salObs = (salReq as VNRequest).results?.first as? VNSaliencyImageObservation,
           let box = salObs.salientObjects?.first?.boundingBox,
           box.width > 0.08, box.height > 0.08 {
            centerX = Float(box.midX)
            centerY = Float(1.0 - box.midY)
            radiusX = min(0.46, max(0.20, Float(box.width) * 0.52))
            radiusY = min(0.46, max(0.20, Float(box.height) * 0.52))
        }

        var centerMask = [UInt8](repeating: 0, count: pixelCount)
        let invW = 1.0 / Float(max(1, width - 1))
        let invH = 1.0 / Float(max(1, height - 1))

        for py in 0..<height {
            let dy = (Float(py) * invH - centerY) / max(radiusY, 0.05)
            let dy4 = dy * dy * dy * dy
            let row = py * width
            for px in 0..<width {
                let dx = (Float(px) * invW - centerX) / max(radiusX, 0.05)
                let superEllipse = powf(dx * dx * dx * dx + dy4, 0.25)
                if superEllipse <= 0.92 {
                    centerMask[row + px] = 255
                } else if superEllipse < 1.08 {
                    let t = 1.0 - (superEllipse - 0.92) / 0.16
                    let smooth = t * t * (3.0 - 2.0 * t)
                    centerMask[row + px] = UInt8(min(255, max(0, Int((smooth * 255.0).rounded()))))
                }
            }
        }
        return centerMask
    }

    static func estimateBorderMedianRGB(
        rgba: [UInt8],
        width: Int,
        height: Int
    ) -> (UInt8, UInt8, UInt8)? {
        guard width >= 4, height >= 4 else { return nil }
        var rs = [UInt8]()
        var gs = [UInt8]()
        var bs = [UInt8]()
        let step = max(1, min(width, height) / 48)

        for x in stride(from: 0, to: width, by: step) {
            let topBase = x * 4
            if rgba[topBase + 3] > 200 {
                rs.append(rgba[topBase])
                gs.append(rgba[topBase + 1])
                bs.append(rgba[topBase + 2])
            }
            let botBase = ((height - 1) * width + x) * 4
            if rgba[botBase + 3] > 200 {
                rs.append(rgba[botBase])
                gs.append(rgba[botBase + 1])
                bs.append(rgba[botBase + 2])
            }
        }
        for y in stride(from: 0, to: height, by: step) {
            let leftBase = (y * width) * 4
            if rgba[leftBase + 3] > 200 {
                rs.append(rgba[leftBase])
                gs.append(rgba[leftBase + 1])
                bs.append(rgba[leftBase + 2])
            }
            let rightBase = (y * width + (width - 1)) * 4
            if rgba[rightBase + 3] > 200 {
                rs.append(rgba[rightBase])
                gs.append(rgba[rightBase + 1])
                bs.append(rgba[rightBase + 2])
            }
        }

        guard rs.count >= 6 else { return nil }
        rs.sort()
        gs.sort()
        bs.sort()
        let mid = rs.count / 2
        return (rs[mid], gs[mid], bs[mid])
    }

    // MARK: Perceptual OKLab Color Science & Deterministic K-Means++ Clustering

    @inline(__always)
    static func srgb8ToLinear(_ v: UInt8) -> Float {
        let x = Float(v) / 255.0
        if x <= 0.04045 {
            return x / 12.92
        } else {
            return powf((x + 0.055) / 1.055, 2.4)
        }
    }

    @inline(__always)
    static func linearToSrgb8(_ linear: Float) -> UInt8 {
        let clamped = min(max(linear, 0.0), 1.0)
        let encoded: Float
        if clamped <= 0.0031308 {
            encoded = 12.92 * clamped
        } else {
            encoded = 1.055 * powf(clamped, 1.0 / 2.4) - 0.055
        }
        return UInt8(min(max((encoded * 255.0).rounded(), 0.0), 255.0))
    }

    @inline(__always)
    static func srgb8ToOklab(r: UInt8, g: UInt8, b: UInt8) -> SIMD3<Float> {
        let rl = srgb8ToLinear(r)
        let gl = srgb8ToLinear(g)
        let bl = srgb8ToLinear(b)

        let l_ = cbrtf(0.41222147 * rl + 0.53633254 * gl + 0.051445995 * bl)
        let m_ = cbrtf(0.21190350 * rl + 0.68069950 * gl + 0.107396960 * bl)
        let s_ = cbrtf(0.08830246 * rl + 0.28171884 * gl + 0.629978700 * bl)

        let L = 0.210454260 * l_ + 0.79361780 * m_ - 0.004072047 * s_
        let a = 1.977998500 * l_ - 2.42859220 * m_ + 0.450593700 * s_
        let bOk = 0.025904037 * l_ + 0.78277177 * m_ - 0.808675770 * s_
        return SIMD3<Float>(L, a, bOk)
    }

    static func oklabToOklchColor(_ lab: SIMD3<Float>) -> OklchColor {
        let L = min(max(lab.x, 0.0), 1.0)
        let a = lab.y
        let b = lab.z

        let l_ = L + 0.3963377774 * a + 0.2158037573 * b
        let m_ = L - 0.1055613458 * a - 0.0638541728 * b
        let s_ = L - 0.0894841775 * a - 1.2914855480 * b

        let lLin = l_ * l_ * l_
        let mLin = m_ * m_ * m_
        let sLin = s_ * s_ * s_

        let rLin = +4.0767416621 * lLin - 3.3077115913 * mLin + 0.2309699292 * sLin
        let gLin = -1.2684380046 * lLin + 2.6097574011 * mLin - 0.3413193965 * sLin
        let bLin = -0.0041960863 * lLin - 0.7034186147 * mLin + 1.7076147010 * sLin

        let r8 = linearToSrgb8(rLin)
        let g8 = linearToSrgb8(gLin)
        let b8 = linearToSrgb8(bLin)

        let c = max(0.0, sqrtf(a * a + b * b))
        var h = atan2f(b, a) * (180.0 / .pi)
        if h < 0.0 {
            h += 360.0
        }
        let hex = String(format: "#%02X%02X%02X", r8, g8, b8)
        return OklchColor(l: L, c: c, h: h, fallbackHex: hex)
    }

    static func computePerceptualOklchPalette(
        from samples: [SIMD3<Float>],
        maxStops: Int
    ) -> [OklchColor] {
        guard !samples.isEmpty else {
            return [OklchColor(l: 0.30, c: 0.03, h: 250.0, fallbackHex: "#2C3E50")]
        }

        let k = min(max(1, maxStops), samples.count)
        if k == 1 {
            let sum = samples.reduce(SIMD3<Float>.zero, +)
            return [oklabToOklchColor(sum / Float(samples.count))]
        }

        // Deterministic k-means++ / farthest-quantile seeding starting near global mean
        let mean = samples.reduce(SIMD3<Float>.zero, +) / Float(samples.count)
        var firstIdx = 0
        var bestMeanDistSq = Float.greatestFiniteMagnitude
        for (i, s) in samples.enumerated() {
            let dSq = simd_distance_squared(s, mean)
            if dSq < bestMeanDistSq {
                bestMeanDistSq = dSq
                firstIdx = i
            }
        }

        var centroids = [SIMD3<Float>]()
        centroids.reserveCapacity(k)
        centroids.append(samples[firstIdx])

        var minDistSq = samples.map { simd_distance_squared($0, centroids[0]) }

        for cIdx in 1..<k {
            let totalD = minDistSq.reduce(Float(0), +)
            if totalD <= 1e-9 {
                break
            }
            // Deterministic quantile target across cumulative squared distance distribution
            let quantile: Float = 0.62 + 0.07 * Float(cIdx % 4)
            let target = totalD * min(0.95, quantile)
            var cumulative: Float = 0
            var chosen = 0
            for i in 0..<samples.count {
                cumulative += minDistSq[i]
                if cumulative >= target {
                    chosen = i
                    break
                }
            }
            let newCentroid = samples[chosen]
            centroids.append(newCentroid)
            for i in 0..<samples.count {
                let dSq = simd_distance_squared(samples[i], newCentroid)
                if dSq < minDistSq[i] {
                    minDistSq[i] = dSq
                }
            }
        }

        let clusterCount = centroids.count
        var counts = [Int](repeating: 0, count: clusterCount)
        var sums = [SIMD3<Float>](repeating: .zero, count: clusterCount)

        for _ in 0..<18 {
            for c in 0..<clusterCount {
                counts[c] = 0
                sums[c] = .zero
            }

            for s in samples {
                var bestC = 0
                var bestDSq = simd_distance_squared(s, centroids[0])
                for c in 1..<clusterCount {
                    let dSq = simd_distance_squared(s, centroids[c])
                    if dSq < bestDSq {
                        bestDSq = dSq
                        bestC = c
                    }
                }
                counts[bestC] += 1
                sums[bestC] += s
            }

            var maxShiftSq: Float = 0.0
            for c in 0..<clusterCount where counts[c] > 0 {
                let updated = sums[c] / Float(counts[c])
                let shiftSq = simd_distance_squared(updated, centroids[c])
                if shiftSq > maxShiftSq {
                    maxShiftSq = shiftSq
                }
                centroids[c] = updated
            }
            if maxShiftSq < 1e-7 {
                break
            }
        }

        // Rank populated clusters by pixel dominance descending and merge near-duplicate stops
        struct PopulatedCluster {
            var lab: SIMD3<Float>
            var count: Int
        }

        let sortedClusters = (0..<clusterCount)
            .compactMap { idx -> PopulatedCluster? in
                guard counts[idx] > 0 else { return nil }
                return PopulatedCluster(lab: centroids[idx], count: counts[idx])
            }
            .sorted { $0.count > $1.count }

        var merged = [PopulatedCluster]()
        for candidate in sortedClusters {
            if let matchIndex = merged.firstIndex(where: { simd_distance($0.lab, candidate.lab) < 0.022 }) {
                let total = merged[matchIndex].count + candidate.count
                let w0 = Float(merged[matchIndex].count) / Float(total)
                let w1 = Float(candidate.count) / Float(total)
                merged[matchIndex].lab = merged[matchIndex].lab * w0 + candidate.lab * w1
                merged[matchIndex].count = total
            } else {
                merged.append(candidate)
            }
        }

        return merged
            .sorted { $0.count > $1.count }
            .prefix(maxStops)
            .map { oklabToOklchColor($0.lab) }
    }
}

// MARK: - Private OCR, PDF & Regex/Heuristic Parsing Helpers

private extension Tier0VisionPipeline {

    static func extractTextFromPDF(at url: URL) throws -> String {
        guard let pdfDoc = PDFDocument(url: url) else {
            throw Tier0VisionError.pdfOpenFailed(url)
        }
        guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw Tier0VisionError.bitmapContextUnavailable
        }

        let pageLimit = min(pdfDoc.pageCount, 12)
        var pageTexts = [String]()
        pageTexts.reserveCapacity(pageLimit)

        for pageIndex in 0..<pageLimit {
            guard let page = pdfDoc.page(at: pageIndex) else { continue }
            let embedded = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let alphaNumCount = embedded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count

            if alphaNumCount >= 24 {
                pageTexts.append(embedded)
            } else if let rasterized = rasterizePDFPage(page, scale: 3.0, colorSpace: srgbSpace) {
                let ocrText = recognizeText(in: rasterized).trimmingCharacters(in: .whitespacesAndNewlines)
                if !ocrText.isEmpty {
                    pageTexts.append(ocrText)
                } else if !embedded.isEmpty {
                    pageTexts.append(embedded)
                }
            } else if !embedded.isEmpty {
                pageTexts.append(embedded)
            }
        }

        return pageTexts.joined(separator: "\n")
    }

    static func rasterizePDFPage(
        _ page: PDFPage,
        scale: CGFloat,
        colorSpace: CGColorSpace
    ) -> CGImage? {
        let mediaBox = page.bounds(for: .mediaBox)
        guard mediaBox.width > 1, mediaBox.height > 1 else { return nil }
        let pixelW = min(3600, max(64, Int((mediaBox.width * scale).rounded())))
        let pixelH = min(4800, max(64, Int((mediaBox.height * scale).rounded())))
        let effectiveScaleX = CGFloat(pixelW) / mediaBox.width
        let effectiveScaleY = CGFloat(pixelH) / mediaBox.height

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: pixelW * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        ctx.saveGState()
        ctx.scaleBy(x: effectiveScaleX, y: effectiveScaleY)
        ctx.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        ctx.restoreGState()

        return ctx.makeImage()
    }

    static func recognizeText(in cgImage: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US", "en-GB", "fr-FR", "it-IT", "de-DE", "ja-JP"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            request.recognitionLevel = .fast
            request.usesCPUOnly = true
            try? handler.perform([request])
        }

        let observations = ((request as VNRequest).results as? [VNRecognizedTextObservation]) ?? []
        guard !observations.isEmpty else { return "" }

        struct TextBox {
            let text: String
            let minX: CGFloat
            let topY: CGFloat
            let height: CGFloat
        }

        let boxes: [TextBox] = observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return TextBox(
                text: trimmed,
                minX: obs.boundingBox.minX,
                topY: 1.0 - obs.boundingBox.midY,
                height: max(0.008, obs.boundingBox.height)
            )
        }.sorted { lhs, rhs in
            if abs(lhs.topY - rhs.topY) > 0.012 {
                return lhs.topY < rhs.topY
            }
            return lhs.minX < rhs.minX
        }

        // Group same-row receipt columns ("Subtotal" ... "$495.00") onto a single logical line
        var groupedRows = [[TextBox]]()
        for box in boxes {
            if var lastRow = groupedRows.last,
               let anchor = lastRow.first,
               abs(box.topY - anchor.topY) <= max(0.014, min(box.height, anchor.height) * 0.62) {
                lastRow.append(box)
                groupedRows[groupedRows.count - 1] = lastRow
            } else {
                groupedRows.append([box])
            }
        }

        return groupedRows.map { row in
            row.sorted { $0.minX < $1.minX }
                .map(\.text)
                .joined(separator: "  ")
        }.joined(separator: "\n")
    }

    // MARK: Regex & Heuristic Field Extractors

    struct ParsedFinancials {
        var price: Double?
        var retailPrice: Double?
        var shippingCost: Double?
        var dutyUsd: Double?
    }

    static func firstMatch(pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: nsRange) else { return nil }
        var groups = [String]()
        groups.reserveCapacity(match.numberOfRanges)
        for idx in 0..<match.numberOfRanges {
            let r = match.range(at: idx)
            if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                groups.append(String(text[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return groups
    }

    static func allMatches(pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: nsRange).map { match in
            (0..<match.numberOfRanges).map { idx in
                let r = match.range(at: idx)
                if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                    return String(text[swiftRange])
                }
                return ""
            }
        }
    }

    static func parseMonetaryToken(_ raw: String) -> Double? {
        var cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard !cleaned.isEmpty else { return nil }

        // Handle European decimal formatting (`1.250,50` or `495,00`) vs US/UK/JP (`1,250.50` or `58,000`)
        if let lastComma = cleaned.lastIndex(of: ","), let lastDot = cleaned.lastIndex(of: ".") {
            if lastComma > lastDot {
                cleaned = cleaned.replacingOccurrences(of: ".", with: "")
                cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        } else if let lastComma = cleaned.lastIndex(of: ",") {
            let digitsAfterComma = cleaned.distance(from: cleaned.index(after: lastComma), to: cleaned.endIndex)
            let commaCount = cleaned.filter { $0 == "," }.count
            if digitsAfterComma == 2 && commaCount == 1 {
                cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
            } else {
                cleaned = cleaned.replacingOccurrences(of: ",", with: "")
            }
        }

        guard let val = Double(cleaned), val >= 0, val <= 5_000_000 else {
            return nil
        }
        return (val * 100.0).rounded() / 100.0
    }

    static func extractCurrencyAmounts(from line: String, requireCurrencyOrDecimal: Bool = false) -> [Double] {
        // Match currency-prefixed or suffixed amounts as well as decimal amounts
        let pattern = #"(?:(?:CA\$|AU\$|US\$|CAD|AUD|CHF|GBP|EUR|JPY|USD|[£€¥￥$])\s*)?(\d{1,3}(?:[.,'’]\d{3})*(?:[.,]\d{2})|\d{1,6}(?:[.,]\d{2})|\d{1,3}(?:,\d{3})+|\d{2,6})(?:\s*(?:USD|GBP|EUR|JPY|CAD|CHF|AUD))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        var results = [Double]()
        for match in regex.matches(in: line, options: [], range: nsRange) {
            guard let fullRange = Range(match.range(at: 0), in: line),
                  let numRange = Range(match.range(at: 1), in: line) else {
                continue
            }
            let fullSlice = String(line[fullRange])
            let numSlice = String(line[numRange])

            // Ignore percentages ("100%"), super wool counts ("130s"), dates ("2026"), or order "#1042"
            if fullRange.upperBound < line.endIndex {
                let nextChar = line[fullRange.upperBound]
                if nextChar == "%" || nextChar == "-" || nextChar == "/" {
                    continue
                }
            }
            if fullRange.lowerBound > line.startIndex {
                let prevChar = line[line.index(before: fullRange.lowerBound)]
                if prevChar == "#" || prevChar == "-" || prevChar == "/" {
                    continue
                }
            }

            let hasCurrencyToken = firstMatch(
                pattern: #"(?:CA\$|AU\$|US\$|CAD|AUD|CHF|GBP|EUR|JPY|USD|[£€¥￥$])"#,
                in: fullSlice
            ) != nil
            let hasDecimal = numSlice.contains(".") || (numSlice.contains(",") && !numSlice.hasSuffix("000"))

            if requireCurrencyOrDecimal && !hasCurrencyToken && !hasDecimal {
                continue
            }

            if let val = parseMonetaryToken(numSlice) {
                results.append(val)
            }
        }
        return results
    }

    static func detectCurrencyInLine(_ line: String) -> String? {
        if let iso = firstMatch(pattern: #"\b(USD|GBP|EUR|JPY|CAD|CHF|AUD)\b"#, in: line), iso.count > 1 {
            return iso[1].uppercased()
        }
        if firstMatch(pattern: #"(?:CA\$|CAD\$|C\$)"#, in: line) != nil { return "CAD" }
        if firstMatch(pattern: #"(?:AU\$|AUD\$|A\$)"#, in: line) != nil { return "AUD" }
        if firstMatch(pattern: #"\bCHF\b"#, in: line) != nil { return "CHF" }
        if line.contains("£") { return "GBP" }
        if line.contains("€") { return "EUR" }
        if line.contains("¥") || line.contains("￥") { return "JPY" }
        if firstMatch(pattern: #"(?:US\$|\$)"#, in: line) != nil { return "USD" }
        return nil
    }

    static func detectPrimaryCurrencyIso(lines: [String], fullText: String) -> String? {
        // 1) Explicit "Currency: GBP" declaration
        if let explicit = firstMatch(pattern: #"\bCurrency\s*[:\-]?\s*(USD|GBP|EUR|JPY|CAD|CHF|AUD)\b"#, in: fullText),
           explicit.count > 1 {
            return explicit[1].uppercased()
        }

        // 2) Currency shown on Total / Sale Price / Subtotal lines (avoids USD customs-duty line overriding a GBP invoice)
        for line in lines {
            if firstMatch(pattern: #"\b(?:Grand\s+Total|Order\s+Total|Total\s+Paid|Amount\s+Paid|Sale\s+Price|Subtotal|Total)\b"#, in: line) != nil,
               firstMatch(pattern: #"\b(?:Duty|Customs|Import)\b"#, in: line) == nil,
               let lineCurrency = detectCurrencyInLine(line) {
                return lineCurrency
            }
        }

        // 3) Majority vote across non-duty lines
        var counts = [String: Int]()
        for line in lines where firstMatch(pattern: #"\b(?:Duty|Customs|Import)\b"#, in: line) == nil {
            if let c = detectCurrencyInLine(line) {
                counts[c, default: 0] += 1
            }
        }
        if let winner = counts.max(by: { $0.value < $1.value })?.key {
            return winner
        }

        return detectCurrencyInLine(fullText)
    }

    static func parseFinancialAmounts(lines: [String]) -> ParsedFinancials {
        var grandTotal: Double?
        var saleOrItemPrice: Double?
        var subtotalPrice: Double?
        var retailPrice: Double?
        var shippingCost: Double?
        var dutyUsd: Double?

        for line in lines {
            let lower = line.lowercased()

            // Dual inline price pattern: e.g. "Was £595.00 Now £420.00" or "MSRP $850.00 Sale $595.00"
            if let dual = firstMatch(
                pattern: #"\b(?:MSRP|RRP|Retail(?:\s+Price)?|Original(?:\s+Price)?|Was)\b[^0-9£€¥￥$]{0,12}(?:(?:CA\$|AU\$|US\$|CAD|AUD|CHF|GBP|EUR|JPY|USD|[£€¥￥$])\s*)?(\d[\d.,'’]*)\b.*?\b(?:Sale(?:\s+Price)?|Now|Your\s+Price|Offer)\b[^0-9£€¥￥$]{0,12}(?:(?:CA\$|AU\$|US\$|CAD|AUD|CHF|GBP|EUR|JPY|USD|[£€¥￥$])\s*)?(\d[\d.,'’]*)"#,
                in: line
            ), dual.count >= 3 {
                if retailPrice == nil, let rp = parseMonetaryToken(dual[1]) {
                    retailPrice = rp
                }
                if saleOrItemPrice == nil, let sp = parseMonetaryToken(dual[2]) {
                    saleOrItemPrice = sp
                }
                continue
            }

            // 1) Customs / Import Duty
            if firstMatch(pattern: #"\b(?:Customs(?:\s+Duty)?|Import\s+(?:Duty|Duties|Fees|Tax(?:es)?)|Duties(?:\s*(?:&|and)\s*Taxes)?|Duty|Tariff|Brokerage)\b"#, in: line) != nil {
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: false)
                if let last = amounts.last, dutyUsd == nil {
                    dutyUsd = last
                }
                continue
            }

            // 2) Shipping / Postage / Express Courier (guard against "Shipping Address: 42 Savile Row")
            if firstMatch(pattern: #"\b(?:Shipping|Postage|Freight|Express\s+Courier|Delivery(?:\s+Fee|\s+Charge|\s+Cost)?)\b"#, in: line) != nil &&
                firstMatch(pattern: #"\b(?:Address|Method|Date|Policy|To|From|Carrier|Tracking)\b"#, in: line) == nil {
                if firstMatch(pattern: #"\b(?:Free|Complimentary|Included)\b"#, in: line) != nil {
                    if shippingCost == nil { shippingCost = 0.0 }
                } else {
                    let strictAmounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: true)
                    if let last = strictAmounts.last {
                        shippingCost = last
                    }
                }
                continue
            }

            // 3) MSRP / Original / Retail Price
            if firstMatch(pattern: #"\b(?:MSRP|RRP|Retail(?:\s+Price)?|Original\s+Price|Orig\.?\s+Price|Regular\s+Price|List\s+Price|Compare\s+At|Was)\b"#, in: line) != nil {
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: false)
                if let last = amounts.last, retailPrice == nil {
                    retailPrice = last
                }
                continue
            }

            // 4) Subtotal
            if firstMatch(pattern: #"\b(?:Subtotal|Sub-Total|Item\s+Subtotal|Merchandise\s+Total)\b"#, in: line) != nil {
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: true)
                if let last = amounts.last {
                    subtotalPrice = last
                }
                continue
            }

            // 5) Grand Total / Order Total / Amount Paid / Total
            if firstMatch(pattern: #"\b(?:Grand\s+Total|Order\s+Total|Total\s+Paid|Amount\s+Paid|Amount\s+Charged|Total\s+Due|Final\s+Total|Net\s+Total)\b"#, in: line) != nil ||
                (firstMatch(pattern: #"^(?:Total)\b"#, in: line) != nil && !lower.contains("tax") && !lower.contains("discount") && !lower.contains("saving")) {
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: false)
                if let last = amounts.last {
                    grandTotal = last
                }
                continue
            }

            // 6) Sale Price / Paid Price
            if firstMatch(pattern: #"\b(?:Sale\s+Price|Your\s+Price|Offer\s+Price|Price\s+Paid|Price)\b"#, in: line) != nil &&
                !lower.contains("unit") {
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: false)
                if let last = amounts.last, saleOrItemPrice == nil {
                    saleOrItemPrice = last
                }
            }
        }

        var resolvedPrice = grandTotal ?? saleOrItemPrice ?? subtotalPrice

        // Fallback for minimal price hangtags containing only a currency amount (e.g. "£495.00")
        if resolvedPrice == nil {
            for line in lines {
                if firstMatch(pattern: #"\b(?:Discount|Savings?|Tax|VAT|GST|Shipping|Duty|Customs|MSRP|RRP|Retail)\b"#, in: line) != nil {
                    continue
                }
                let amounts = extractCurrencyAmounts(from: line, requireCurrencyOrDecimal: true)
                if let first = amounts.first, first > 0 {
                    resolvedPrice = first
                    break
                }
            }
        }

        return ParsedFinancials(
            price: resolvedPrice,
            retailPrice: retailPrice,
            shippingCost: shippingCost,
            dutyUsd: dutyUsd
        )
    }

    static func extractOrderReference(lines: [String], fullText: String) -> String? {
        let patterns: [(String, String)] = [
            (#"\b(Order)\s*(?:No\.?|Number|Ref(?:erence)?|ID|#)?\s*[:#\-]?\s*#?([A-Z0-9][A-Z0-9\-]{2,26})\b"#, "Order #"),
            (#"\b(Invoice)\s*(?:No\.?|Number|Ref(?:erence)?|ID|#)?\s*[:#\-]?\s*#?([A-Z0-9][A-Z0-9\-]{2,26})\b"#, "Invoice #"),
            (#"\b(Confirmation)\s*(?:No\.?|Number|#)\s*[:#\-]?\s*#?([A-Z0-9][A-Z0-9\-]{3,26})\b"#, "Order #")
        ]

        let stopWords: Set<String> = [
            "TOTAL", "SUMMARY", "DATE", "STATUS", "HISTORY", "DETAILS", "CONFIRMATION", "NUMBER", "RECEIPT", "PAID"
        ]

        for line in lines {
            for (pattern, prefix) in patterns {
                let matches = allMatches(pattern: pattern, in: line)
                for groups in matches where groups.count >= 3 {
                    let token = groups[2].trimmingCharacters(in: CharacterSet(charactersIn: ".:,;"))
                    if stopWords.contains(token.uppercased()) { continue }
                    let hasDigit = token.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
                    guard hasDigit else { continue }
                    return "\(prefix)\(token)"
                }
            }
        }
        return nil
    }

    static func extractCarrierAndTracking(lines: [String], fullText: String) -> (String?, String?) {
        let carrierRules: [(pattern: String, canonical: String)] = [
            (#"\bDHL(?:\s+Express|\s+Global|\s+eCommerce)?\b"#, "DHL"),
            (#"\b(?:FedEx|Federal\s+Express)\b"#, "FedEx"),
            (#"\b(?:UPS|United\s+Parcel\s+Service)\b"#, "UPS"),
            (#"\b(?:USPS|United\s+States\s+Postal\s+Service)\b"#, "USPS"),
            (#"\bRoyal\s+Mail\b"#, "Royal Mail"),
            (#"\b(?:Parcelforce|Parcel\s+Force)\b"#, "Parcelforce"),
            (#"\bDPD(?:\s+Local|\s+UK)?\b"#, "DPD")
        ]

        var carrier: String?
        for rule in carrierRules {
            if firstMatch(pattern: rule.pattern, in: fullText) != nil {
                carrier = rule.canonical
                break
            }
        }

        var tracking: String?
        let labeledTrackingPattern = #"\b(?:Tracking(?:\s*(?:No\.?|Number|ID|Code|#))?|Waybill(?:\s*(?:No\.?|Number|#))?|AWB|Consignment(?:\s*(?:No\.?|#))?)\s*[:#\-]?\s*([A-Z0-9][A-Z0-9\-]{7,29})\b"#
        for line in lines {
            if let match = firstMatch(pattern: labeledTrackingPattern, in: line), match.count >= 2 {
                let candidate = match[1]
                let digitCount = candidate.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
                if digitCount >= 5 {
                    tracking = candidate
                    break
                }
            }
        }

        // Unlabeled industry-standard carrier tracking code patterns
        if tracking == nil {
            if let ups = firstMatch(pattern: #"\b(1Z[A-Z0-9]{16})\b"#, in: fullText), ups.count >= 2 {
                tracking = ups[1].uppercased()
                if carrier == nil { carrier = "UPS" }
            } else if let s10 = firstMatch(pattern: #"\b([A-Z]{2}\d{9}(?:GB|US|FR|IT|DE|JP|CA|CH|AU))\b"#, in: fullText), s10.count >= 2 {
                tracking = s10[1].uppercased()
                if carrier == nil && tracking?.hasSuffix("GB") == true {
                    carrier = "Royal Mail"
                }
            } else if let dhlJd = firstMatch(pattern: #"\b(JD\d{18})\b"#, in: fullText), dhlJd.count >= 2 {
                tracking = dhlJd[1].uppercased()
                if carrier == nil { carrier = "DHL" }
            } else if let usps = firstMatch(pattern: #"\b(9[2345]\d{18,20})\b"#, in: fullText), usps.count >= 2 {
                tracking = usps[1]
                if carrier == nil { carrier = "USPS" }
            }
        }

        return (carrier, tracking)
    }

    static func extractFiberComposition(lines: [String], fullText: String) -> String? {
        // 1) Percentage-based textile composition (supports single & multi-fiber blends)
        let fiberNouns = [
            "Pure\\s+Cashmere", "Scottish\\s+Cashmere", "Baby\\s+Cashmere", "Cashmere",
            "Virgin\\s+Wool", "Merino\\s+Wool", "Extrafine\\s+Merino\\s+Wool", "Lambswool",
            "Shetland\\s+Wool", "Worsted\\s+Wool", "Wool",
            "Mulberry\\s+Silk", "Tussah\\s+Silk", "Silk",
            "Irish\\s+Linen", "Belgian\\s+Linen", "Linen", "Flax",
            "Sea\\s+Island\\s+Cotton", "Egyptian\\s+Cotton", "Supima\\s+Cotton", "Pima\\s+Cotton",
            "Organic\\s+Cotton", "Waxed\\s+Cotton", "Cotton",
            "Baby\\s+Alpaca", "Alpaca", "Mohair", "Vicuna", "Vicuña", "Camel\\s+Hair", "Camelhair",
            "Yak", "Angora", "Hemp", "Ramie",
            "Cupro", "Bemberg", "Lyocell", "Tencel", "Modal", "Viscose", "Rayon", "Acetate",
            "Polyamide", "Nylon", "Polyester", "Elastane", "Spandex",
            "Calfskin", "Suede", "Leather", "Goose\\s+Down", "Down"
        ].joined(separator: "|")

        let pctSegmentPattern = "\\b(\\d{1,3})\\s*%\\s*(?:Pure\\s+)?(\(fiberNouns))\\b"
        for line in lines {
            let matches = allMatches(pattern: pctSegmentPattern, in: line)
            if !matches.isEmpty {
                let formattedSegments = matches.compactMap { groups -> String? in
                    guard groups.count >= 3 else { return nil }
                    let pct = groups[1]
                    let rawFiber = groups[2]
                        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    // Preserve "Pure Cashmere" if explicitly matched in full slice, otherwise clean title case
                    let fullSeg = groups[0]
                    let hasPure = fullSeg.range(of: "pure", options: .caseInsensitive) != nil &&
                        rawFiber.range(of: "pure", options: .caseInsensitive) == nil
                    let titled = titleCaseWords(hasPure ? "Pure \(rawFiber)" : rawFiber)
                    return "\(pct)% \(titled)"
                }
                if !formattedSegments.isEmpty {
                    return formattedSegments.joined(separator: ", ")
                }
            }
        }

        // 2) Super-number worsted wool mill grades (e.g. "Super 130s Worsted Wool", "Super 150's Merino Wool")
        let superWoolPattern = #"\b(Super\s+1[0-9]0['’]?s\s+(?:Worsted\s+Wool|Merino\s+Wool|Wool\s+Flannel|Flannel|Wool))\b"#
        if let superMatch = firstMatch(pattern: superWoolPattern, in: fullText), superMatch.count >= 2 {
            let cleaned = superMatch[1].replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            return normalizeSuperWoolCasing(cleaned)
        }

        // 3) Heritage leather & artisanal textile designations
        let heritageMaterials: [(pattern: String, canonical: String)] = [
            (#"\bShell\s+Cordovan\b"#, "Shell Cordovan"),
            (#"\bBox\s+Calf(?:skin)?\b"#, "Box Calfskin"),
            (#"\bPebble\s+Grain\s+Calf(?:skin)?\b"#, "Pebble Grain Calf"),
            (#"\bReverse\s+Calf\s+Suede\b"#, "Reverse Calf Suede"),
            (#"\bCalfskin\s+Suede\b"#, "Calfskin Suede"),
            (#"\bFull[\-\s]Grain\s+Calf(?:skin)?\b"#, "Full-Grain Calfskin"),
            (#"\bWaxed\s+Cotton\b"#, "Waxed Cotton"),
            (#"\bSelvedge\s+Denim\b"#, "Selvedge Denim"),
            (#"\bSelvedge\s+Oxford\b"#, "Selvedge Oxford"),
            (#"\bHarris\s+Tweed\b"#, "Harris Tweed"),
            (#"\bDonegal\s+Tweed\b"#, "Donegal Tweed"),
            (#"\bGrenadine\s+Silk\b"#, "Grenadine Silk"),
            (#"\bIrish\s+Linen\b"#, "Irish Linen"),
            (#"\bBelgian\s+Linen\b"#, "Belgian Linen"),
            (#"\bWool\s+Flannel\b"#, "Wool Flannel"),
            (#"\bWorsted\s+Wool\b"#, "Worsted Wool")
        ]

        for material in heritageMaterials {
            if firstMatch(pattern: material.pattern, in: fullText) != nil {
                return material.canonical
            }
        }

        return nil
    }

    static func titleCaseWords(_ raw: String) -> String {
        raw.split(separator: " ").map { word in
            let lower = word.lowercased()
            guard let first = lower.first else { return "" }
            return String(first).uppercased() + lower.dropFirst()
        }.joined(separator: " ")
    }

    static func normalizeSuperWoolCasing(_ raw: String) -> String {
        raw.split(separator: " ").map { token in
            let lower = token.lowercased()
            if lower.first?.isNumber == true {
                return lower.replacingOccurrences(of: "’", with: "'")
            }
            guard let first = lower.first else { return "" }
            return String(first).uppercased() + lower.dropFirst()
        }.joined(separator: " ")
    }
}
