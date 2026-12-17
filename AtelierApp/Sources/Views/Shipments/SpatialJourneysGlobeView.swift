import SwiftUI
import AppKit
import SceneKit
import CoreGraphics
import simd
#if canImport(AtelierCore)
import AtelierCore
#endif

// MARK: - Journeys Left-Stack Mode

public enum SpatialJourneysMode: String, CaseIterable, Identifiable, Sendable {
    case dispatches = "Dispatches"
    case supplyChainOrigins = "Mill → Maker Origins"

    public var id: String { rawValue }
}

// MARK: - Camera Focus Target

private enum GlobeCameraFocusKind: Equatable {
    case routeOverview
    case singleWaypoint(Int)
}

private struct GlobeCameraFocusRequest: Equatable {
    var kind: GlobeCameraFocusKind
    var token: Int
}

// MARK: - Exact Equirectangular <-> 3D Sphere Geodesic Mathematics

private enum AtelierGlobeMath {
    static let sphereRadius: Float = 1.0
    static let arcSampleSegments: Int = 36
    static let peakAltitudeRatio: Float = 0.085

    /// Maps `(lat, lon)` in degrees to SceneKit `SCNSphere` Cartesian coordinates:
    /// - `u = 0.5` (`lon = 0°`, Prime Meridian) -> `+Z` (`x = 0, z = +R`)
    /// - `u = 0.75` (`lon = +90°` East) -> `+X` (`x = +R, z = 0`)
    /// - `u = 0.25` (`lon = -90°` West, New Orleans) -> `-X` (`x = -R, z = 0`)
    /// - `v = 0.0` (`lat = +90°` North Pole) -> `+Y` (`y = +R`)
    /// Matches CoreGraphics equirectangular `(u = (lon + 180)/360, v = (90 - lat)/180)` 1-for-1.
    @inline(__always)
    static func unitVector(lat: Double, lon: Double) -> SIMD3<Float> {
        let latRad = lat * .pi / 180.0
        let lonRad = lon * .pi / 180.0
        let cosLat = cos(latRad)
        let x = cosLat * sin(lonRad)
        let y = sin(latRad)
        let z = cosLat * cos(lonRad)
        let raw = SIMD3<Float>(Float(x), Float(y), Float(z))
        let len = simd_length(raw)
        return len > 1e-6 ? (raw / len) : SIMD3<Float>(0, 0, 1)
    }

    @inline(__always)
    static func surfacePosition(for coord: GeoCoordinate, radius: Float = sphereRadius) -> SIMD3<Float> {
        unitVector(lat: coord.lat, lon: coord.lon) * radius
    }

    /// Great-circle spherical linear interpolation with numerical guards for coincident and antipodal vectors.
    static func slerpUnit(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        let clampedT = min(max(t, 0.0), 1.0)
        let ua = simd_normalize(a)
        let ub = simd_normalize(b)
        let dotVal = min(max(simd_dot(ua, ub), -1.0), 1.0)

        if dotVal > 0.99995 {
            let lerped = ua + (ub - ua) * clampedT
            let len = simd_length(lerped)
            return len > 1e-6 ? (lerped / len) : ua
        }

        if dotVal < -0.9995 {
            let refAxis = abs(ua.y) < 0.85 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
            let ortho = simd_normalize(simd_cross(ua, refAxis))
            let angle = Float.pi * clampedT
            return simd_normalize(ua * cos(angle) + ortho * sin(angle))
        }

        let omega = acos(dotVal)
        let sinOmega = sin(omega)
        guard abs(sinOmega) > 1e-5 else { return ua }
        let wA = sin((1.0 - clampedT) * omega) / sinOmega
        let wB = sin(clampedT * omega) / sinOmega
        return simd_normalize(ua * wA + ub * wB)
    }

    /// Samples `36` great-circle intervals (`37` points) lifted smoothly above the marble sphere:
    /// `altitude = R * (1.0 + 0.085 * sin(.pi * t))`.
    static func elevatedArcPoints(
        from start: GeoCoordinate,
        to end: GeoCoordinate,
        radius: Float = sphereRadius,
        segments: Int = arcSampleSegments
    ) -> [SIMD3<Float>] {
        let u0 = unitVector(lat: start.lat, lon: start.lon)
        let u1 = unitVector(lat: end.lat, lon: end.lon)
        let count = max(segments, 4)

        var points: [SIMD3<Float>] = []
        points.reserveCapacity(count + 1)
        for i in 0...count {
            let t = Float(i) / Float(count)
            let dir = slerpUnit(u0, u1, t: t)
            let altitude = radius * (1.0 + peakAltitudeRatio * sin(Float.pi * t))
            points.append(dir * altitude)
        }
        return points
    }

    /// Computes midpoint, length, and rotation quaternion aligning a local Y-axis cylinder `(0, 1, 0)` from `pA` to `pB`.
    static func cylinderTransform(
        from pA: SIMD3<Float>,
        to pB: SIMD3<Float>
    ) -> (midpoint: SIMD3<Float>, length: Float, orientation: simd_quatf)? {
        let delta = pB - pA
        let length = simd_length(delta)
        guard length > 1e-5 else { return nil }
        let dir = delta / length
        let yAxis = SIMD3<Float>(0, 1, 0)
        let dotVal = simd_dot(yAxis, dir)

        let quat: simd_quatf
        if dotVal < -0.9999 {
            quat = simd_quatf(angle: Float.pi, axis: SIMD3<Float>(1, 0, 0))
        } else if dotVal > 0.9999 {
            quat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        } else {
            quat = simd_quatf(from: yAxis, to: dir)
        }
        return ((pA + pB) * 0.5, length, quat)
    }

    /// Computes a quaternion orienting local `+Y` normal perpendicular to the sphere surface at `surfaceNormal`.
    static func surfaceTangentOrientation(normal: SIMD3<Float>) -> simd_quatf {
        let n = simd_normalize(normal)
        let yAxis = SIMD3<Float>(0, 1, 0)
        let dotVal = simd_dot(yAxis, n)
        if dotVal < -0.9999 {
            return simd_quatf(angle: Float.pi, axis: SIMD3<Float>(1, 0, 0))
        } else if dotVal > 0.9999 {
            return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        }
        return simd_quatf(from: yAxis, to: n)
    }

    /// Computes ideal camera viewing direction & orbital distance to frame a full multi-hop route without clipping.
    static func routeOverviewCameraVector(for waypoints: [ShipmentWaypoint]) -> (direction: SIMD3<Float>, distance: Float) {
        guard !waypoints.isEmpty else {
            // Default mid-Atlantic atelier vista framing Western Europe & Eastern North America
            return (unitVector(lat: 38.0, lon: -38.0), 2.85)
        }
        if waypoints.count == 1 {
            let dir = unitVector(lat: waypoints[0].coord.lat, lon: waypoints[0].coord.lon)
            return (dir, 2.58)
        }

        let vectors = waypoints.map { unitVector(lat: $0.coord.lat, lon: $0.coord.lon) }
        var sum = SIMD3<Float>.zero
        for v in vectors {
            sum += v
        }

        var maxAngle: Float = 0
        for i in 0..<vectors.count {
            for j in (i + 1)..<vectors.count {
                let d = min(max(simd_dot(vectors[i], vectors[j]), -1.0), 1.0)
                maxAngle = max(maxAngle, acos(d))
            }
        }

        let dir: SIMD3<Float>
        if simd_length(sum) > 0.15 {
            var normalized = simd_normalize(sum)
            // Keep camera comfortably above deep southern tilt on wide trans-oceanic routes
            if maxAngle > 1.4 && normalized.y < 0.24 {
                normalized = simd_normalize(SIMD3<Float>(normalized.x, 0.34, normalized.z))
            }
            dir = normalized
        } else {
            // Nearly antipodal route: face midpoint of the first active leg tilted toward northern hemisphere
            let mid = slerpUnit(vectors[0], vectors[vectors.count - 1], t: 0.5)
            dir = simd_normalize(SIMD3<Float>(mid.x, max(mid.y, 0.36), mid.z))
        }

        // Scale orbital distance smoothly from 2.58 (regional Europe/US) up to 3.22 (trans-Pacific / global)
        let normalizedSpan = min(max(maxAngle / Float.pi, 0.0), 1.0)
        let distance: Float = 2.58 + normalizedSpan * 0.66
        return (dir, distance)
    }

    static func formattedCoordinates(_ coord: GeoCoordinate) -> String {
        let latHem = coord.lat >= 0 ? "N" : "S"
        let lonHem = coord.lon >= 0 ? "E" : "W"
        return String(
            format: "%07.4f° %@  ·  %08.4f° %@",
            abs(coord.lat),
            latHem,
            abs(coord.lon),
            lonHem
        )
    }
}

// MARK: - 100% Offline Procedural 2048×1024 Honed Marble & Champagne Gold Cartographic Atlas

private enum AtelierCartographicAtlas {
    private static let cacheLock = NSLock()
    private static var cachedLightTexture: NSImage?
    private static var cachedDarkTexture: NSImage?

    static func equirectangularTexture(isDark: Bool) -> NSImage {
        cacheLock.lock()
        defer { cacheLock.unlock() }

        if isDark, let hit = cachedDarkTexture {
            return hit
        }
        if !isDark, let hit = cachedLightTexture {
            return hit
        }

        let generated = renderCartographicTexture(isDark: isDark)
        if isDark {
            cachedDarkTexture = generated
        } else {
            cachedLightTexture = generated
        }
        return generated
    }

    @inline(__always)
    private static func project(lat: Double, lon: Double, width: CGFloat, height: CGFloat) -> CGPoint {
        let u = (lon + 180.0) / 360.0
        let v = (90.0 - lat) / 180.0
        return CGPoint(x: CGFloat(u) * width, y: CGFloat(v) * height)
    }

    private static func buildPath(
        for polygon: [(Double, Double)],
        width: CGFloat,
        height: CGFloat
    ) -> CGPath? {
        guard polygon.count >= 3 else { return nil }
        let path = CGMutablePath()
        let first = project(lat: polygon[0].0, lon: polygon[0].1, width: width, height: height)
        path.move(to: first)
        for idx in 1..<polygon.count {
            let pt = project(lat: polygon[idx].0, lon: polygon[idx].1, width: width, height: height)
            path.addLine(to: pt)
        }
        path.closeSubpath()
        return path
    }

    private static func renderCartographicTexture(isDark: Bool) -> NSImage {
        let widthPx = 2048
        let heightPx = 1024
        let w = CGFloat(widthPx)
        let h = CGFloat(heightPx)

        let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: widthPx,
            height: heightPx,
            bitsPerComponent: 8,
            bytesPerRow: widthPx * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: NSSize(width: w, height: h))
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        // Flip vertical axis so (0, 0) is top-left (lat = +90° North Pole, lon = -180°),
        // matching SCNSphere's equirectangular UV layout 1-for-1.
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1.0, y: -1.0)

        func makeColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
            CGColor(colorSpace: colorSpace, components: [r, g, b, a])
                ?? CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }

        // Palette stops:
        // Ocean: Honed Carrara warm chalk (#ECEAE4) in Light / Deep Pietra obsidian-slate (#121417) in Dark
        // Land:  Honed mineral marble (#FAF9F5) in Light / Honed dark Pietra marble (#1F2228) in Dark
        // Gold:  Brushed Dore (#9A7B3E) in Light / 24k Champagne Gold (#D4AF6A) in Dark
        let oceanColor: CGColor = isDark
            ? makeColor(0x12 / 255.0, 0x14 / 255.0, 0x17 / 255.0)
            : makeColor(0xEC / 255.0, 0xEA / 255.0, 0xE4 / 255.0)

        let landColor: CGColor = isDark
            ? makeColor(0x1F / 255.0, 0x22 / 255.0, 0x28 / 255.0)
            : makeColor(0xFA / 255.0, 0xF9 / 255.0, 0xF5 / 255.0)

        let goldR: CGFloat = isDark ? (0xD4 / 255.0) : (0x9A / 255.0)
        let goldG: CGFloat = isDark ? (0xAF / 255.0) : (0x7B / 255.0)
        let goldB: CGFloat = isDark ? (0x6A / 255.0) : (0x3E / 255.0)

        func goldCGColor(alpha: CGFloat) -> CGColor {
            makeColor(goldR, goldG, goldB, alpha)
        }

        // 1. Fill Honed Stone Ocean Canvas
        ctx.setFillColor(oceanColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Subtle honed stone mineral depth bands & veining across the ocean basin
        drawHonedMarbleVeins(
            in: ctx,
            width: w,
            height: h,
            color: isDark
                ? makeColor(0.20, 0.22, 0.26, 0.16)
                : makeColor(0.86, 0.85, 0.82, 0.30),
            seedOffset: 0.0,
            veinCount: 16
        )

        // 2. Ocean 15° Latitude & Longitude Graticule + Equator & Prime Meridian
        drawGraticule(in: ctx, width: w, height: h, goldColor: goldCGColor, opacityScale: 1.0)

        // 3. Vector Continental Landmasses Filled in Honed Mineral Marble
        let landPaths: [CGPath] = continentalPolygons.compactMap { poly in
            buildPath(for: poly, width: w, height: h)
        }

        // Subtle coastal shadow halo in ocean before filling continents
        ctx.saveGState()
        ctx.setStrokeColor(
            isDark
                ? makeColor(0.03, 0.04, 0.05, 0.55)
                : makeColor(0.76, 0.73, 0.67, 0.32)
        )
        ctx.setLineWidth(3.0)
        ctx.setLineJoin(.round)
        for path in landPaths {
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Fill all continental polygons
        ctx.saveGState()
        let combinedLand = CGMutablePath()
        for path in landPaths {
            combinedLand.addPath(path)
            ctx.setFillColor(landColor)
            ctx.addPath(path)
            ctx.fillPath()
        }

        // Clip subtle mineral marble veining inside continental landmasses
        ctx.addPath(combinedLand)
        ctx.clip()
        drawHonedMarbleVeins(
            in: ctx,
            width: w,
            height: h,
            color: isDark
                ? makeColor(0.34, 0.36, 0.42, 0.20)
                : makeColor(0.85, 0.83, 0.79, 0.34),
            seedOffset: 1.7,
            veinCount: 22
        )
        drawHonedMarbleVeins(
            in: ctx,
            width: w,
            height: h,
            color: goldCGColor(alpha: isDark ? 0.075 : 0.065),
            seedOffset: 3.9,
            veinCount: 10
        )
        // Faint graticule continuation over landmasses for authentic cartographic engraving
        drawGraticule(in: ctx, width: w, height: h, goldColor: goldCGColor, opacityScale: 0.42)
        ctx.restoreGState()

        // 4. Stroke 1.2px Brushed Champagne-Gold Coastline Borders
        ctx.saveGState()
        ctx.setStrokeColor(goldCGColor(alpha: isDark ? 0.78 : 0.80))
        ctx.setLineWidth(1.2)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        for path in landPaths {
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()

        // 5. Carve Major Inland Seas & Great Lakes (so Chicago, Wisconsin & Toronto sit on authentic shorelines)
        let lakePaths: [CGPath] = inlandWaterPolygons.compactMap { poly in
            buildPath(for: poly, width: w, height: h)
        }
        ctx.saveGState()
        for lake in lakePaths {
            ctx.setFillColor(oceanColor)
            ctx.addPath(lake)
            ctx.fillPath()

            ctx.setStrokeColor(goldCGColor(alpha: isDark ? 0.58 : 0.62))
            ctx.setLineWidth(0.95)
            ctx.addPath(lake)
            ctx.strokePath()
        }
        ctx.restoreGState()

        guard let cgImage = ctx.makeImage() else {
            return NSImage(size: NSSize(width: w, height: h))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: w, height: h))
    }

    private static func drawHonedMarbleVeins(
        in ctx: CGContext,
        width: CGFloat,
        height: CGFloat,
        color: CGColor,
        seedOffset: Double,
        veinCount: Int
    ) {
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)

        for idx in 0..<veinCount {
            let phase = Double(idx) * 0.68 + seedOffset
            let baseY = CGFloat((Double(idx) + 0.5) / Double(veinCount)) * height
            let amp1 = CGFloat(18.0 + 14.0 * sin(phase * 1.3))
            let amp2 = CGFloat(8.0 + 7.0 * cos(phase * 2.1))
            let lineWidth = CGFloat(0.65 + 0.75 * abs(sin(phase * 1.7)))

            let path = CGMutablePath()
            let steps = 64
            for step in 0...steps {
                let u = Double(step) / Double(steps)
                let x = CGFloat(u) * width
                let wave = amp1 * CGFloat(sin(u * .pi * 4.0 + phase))
                    + amp2 * CGFloat(cos(u * .pi * 10.0 - phase * 1.4))
                let pt = CGPoint(x: x, y: baseY + wave)
                if step == 0 {
                    path.move(to: pt)
                } else {
                    path.addLine(to: pt)
                }
            }
            ctx.setLineWidth(lineWidth)
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func drawGraticule(
        in ctx: CGContext,
        width: CGFloat,
        height: CGFloat,
        goldColor: (CGFloat) -> CGColor,
        opacityScale: CGFloat
    ) {
        ctx.saveGState()

        // 15° Latitude parallels (-75° to +75°)
        for latDeg in stride(from: -75, through: 75, by: 15) where latDeg != 0 {
            let isMajor = (latDeg % 30 == 0)
            let y = project(lat: Double(latDeg), lon: 0, width: width, height: height).y
            ctx.setStrokeColor(goldColor((isMajor ? 0.24 : 0.14) * opacityScale))
            ctx.setLineWidth(isMajor ? 0.85 : 0.65)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: width, y: y))
            ctx.strokePath()
        }

        // 15° Longitude meridians (-180° to +165°)
        for lonDeg in stride(from: -180, through: 165, by: 15) where lonDeg != 0 {
            let isMajor = (lonDeg % 30 == 0)
            let x = project(lat: 0, lon: Double(lonDeg), width: width, height: height).x
            // Terminate polar convergence cleanly at ±75° so poles remain honed stone
            let yTop = project(lat: 75, lon: Double(lonDeg), width: width, height: height).y
            let yBot = project(lat: -75, lon: Double(lonDeg), width: width, height: height).y
            ctx.setStrokeColor(goldColor((isMajor ? 0.24 : 0.14) * opacityScale))
            ctx.setLineWidth(isMajor ? 0.85 : 0.65)
            ctx.move(to: CGPoint(x: x, y: yTop))
            ctx.addLine(to: CGPoint(x: x, y: yBot))
            ctx.strokePath()
        }

        // Subtle dashed Tropics (±23.44°)
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [4.5, 5.5])
        ctx.setStrokeColor(goldColor(0.18 * opacityScale))
        ctx.setLineWidth(0.65)
        for tropicLat in [23.44, -23.44] {
            let y = project(lat: tropicLat, lon: 0, width: width, height: height).y
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: width, y: y))
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Equator (lat = 0°) & Prime Meridian (lon = 0°) in Brushed Dore / Champagne Gold
        let equatorY = project(lat: 0, lon: 0, width: width, height: height).y
        let primeX = project(lat: 0, lon: 0, width: width, height: height).x

        ctx.setStrokeColor(goldColor(0.42 * opacityScale))
        ctx.setLineWidth(1.15)
        ctx.move(to: CGPoint(x: 0, y: equatorY))
        ctx.addLine(to: CGPoint(x: width, y: equatorY))
        ctx.strokePath()

        let primeTop = project(lat: 82, lon: 0, width: width, height: height).y
        let primeBot = project(lat: -82, lon: 0, width: width, height: height).y
        ctx.move(to: CGPoint(x: primeX, y: primeTop))
        ctx.addLine(to: CGPoint(x: primeX, y: primeBot))
        ctx.strokePath()

        // Horological 5° vernier registration ticks along Equator & Prime Meridian
        ctx.setStrokeColor(goldColor(0.34 * opacityScale))
        ctx.setLineWidth(0.75)
        for lonTick in stride(from: -175, through: 175, by: 5) {
            let x = project(lat: 0, lon: Double(lonTick), width: width, height: height).x
            let tickHalf: CGFloat = (lonTick % 15 == 0) ? 4.5 : 2.5
            ctx.move(to: CGPoint(x: x, y: equatorY - tickHalf))
            ctx.addLine(to: CGPoint(x: x, y: equatorY + tickHalf))
            ctx.strokePath()
        }
        for latTick in stride(from: -75, through: 75, by: 5) {
            let y = project(lat: Double(latTick), lon: 0, width: width, height: height).y
            let tickHalf: CGFloat = (latTick % 15 == 0) ? 4.5 : 2.5
            ctx.move(to: CGPoint(x: primeX - tickHalf, y: y))
            ctx.addLine(to: CGPoint(x: primeX + tickHalf, y: y))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }

    // MARK: - Offline Multi-Point Vector Coastline Polygons (lat, lon)

    private static let continentalPolygons: [[(Double, Double)]] = [
        // 1. North & Central America (Alaska -> Arctic -> Hudson Bay -> New England -> Florida -> Gulf/New Orleans -> Panama -> Pacific)
        [
            (71.3, -156.8), (70.3, -148.0), (69.6, -139.0), (69.4, -133.0), (68.7, -126.0),
            (68.2, -115.0), (68.5, -106.0), (69.5, -95.0), (67.0, -88.0), (64.5, -83.0),
            (63.2, -90.5), (60.8, -94.2), (58.8, -94.0), (57.0, -92.2), (55.2, -85.0),
            (51.5, -80.4), (54.5, -79.5), (58.5, -78.2), (62.3, -78.0), (62.5, -73.5),
            (60.5, -69.5), (58.8, -66.5), (60.2, -64.5), (56.5, -61.2), (52.2, -55.7),
            (51.4, -57.1), (50.2, -61.0), (49.2, -66.5), (48.0, -64.5), (46.2, -60.0),
            (44.6, -63.5), (43.5, -65.6), (45.1, -66.9), (43.8, -69.8), (42.8, -70.8),
            (42.0, -70.1), (41.5, -70.7), (41.2, -72.0), (40.6, -73.9), (39.5, -74.3),
            (38.5, -75.1), (37.0, -76.0), (35.2, -75.5), (33.9, -78.0), (32.1, -80.8),
            (30.4, -81.4), (28.5, -80.6), (25.8, -80.1), (25.1, -80.9), (26.4, -81.9),
            (27.8, -82.8), (29.9, -84.4), (30.2, -87.5), (30.2, -89.0), (29.2, -89.2),
            (29.6, -91.3), (29.7, -93.8), (28.8, -95.6), (27.5, -97.3), (25.9, -97.2),
            (22.3, -97.8), (19.2, -96.1), (18.4, -93.2), (19.8, -90.5), (21.3, -89.7),
            (21.5, -87.1), (18.5, -88.0), (15.8, -88.6), (15.9, -85.8), (15.0, -83.2),
            (11.0, -83.8), (9.8, -82.8), (9.4, -79.8), (8.6, -77.5), (7.6, -77.9),
            (8.3, -79.5), (7.3, -80.5), (8.4, -82.9), (10.5, -85.8), (12.5, -87.2),
            (13.7, -90.1), (14.6, -92.2), (16.1, -94.8), (15.8, -97.0), (17.9, -102.2),
            (20.5, -105.5), (23.2, -106.4), (26.0, -109.4), (29.0, -112.2), (31.5, -114.7),
            (30.0, -114.6), (26.8, -111.9), (22.9, -109.9), (24.8, -112.2), (27.8, -115.0),
            (30.5, -116.0), (32.6, -117.1), (34.0, -118.5), (34.5, -120.6), (36.8, -121.9),
            (37.8, -122.5), (40.4, -124.4), (43.4, -124.3), (46.2, -124.0), (48.4, -124.7),
            (49.2, -123.2), (50.8, -127.8), (54.2, -130.3), (57.5, -135.8), (59.6, -139.8),
            (60.5, -146.5), (59.8, -151.5), (57.8, -155.8), (55.0, -162.8), (58.6, -161.8),
            (60.5, -165.4), (63.4, -162.0), (64.6, -166.4), (66.5, -164.0), (68.4, -166.6),
            (70.5, -160.2)
        ],
        // Vancouver Island (Victoria, BC)
        [
            (48.35, -123.35), (48.60, -124.75), (49.85, -127.15), (50.75, -128.40),
            (50.60, -127.10), (49.95, -125.20), (49.15, -123.85)
        ],
        // Baffin Island & Canadian Arctic Archipelago
        [
            (62.2, -66.2), (65.8, -62.5), (68.5, -66.8), (71.5, -73.5), (73.6, -84.0),
            (71.0, -88.0), (68.2, -82.5), (65.4, -77.8), (63.8, -72.5)
        ],
        [
            (69.0, -102.0), (70.5, -117.0), (73.2, -115.0), (73.0, -100.0)
        ],
        [
            (75.5, -96.0), (76.5, -80.0), (80.5, -72.0), (82.0, -85.0), (78.5, -96.0)
        ],
        // Newfoundland
        [
            (46.7, -53.1), (47.6, -59.3), (50.2, -57.6), (51.6, -55.5), (49.5, -53.8), (47.5, -52.7)
        ],
        // Greenland
        [
            (59.9, -44.0), (62.5, -42.2), (65.6, -37.2), (68.8, -27.0), (72.5, -22.0),
            (77.0, -18.8), (81.6, -13.0), (83.4, -32.0), (82.0, -52.0), (78.2, -72.5),
            (76.0, -68.0), (73.0, -56.0), (69.2, -53.5), (65.0, -52.5), (61.2, -48.5)
        ],
        // Iceland
        [
            (63.4, -19.2), (63.9, -22.7), (65.7, -24.2), (66.5, -22.4), (66.4, -16.0),
            (65.2, -13.6), (64.2, -15.2)
        ],
        // Cuba, Hispaniola & Puerto Rico
        [
            (21.9, -84.9), (23.1, -82.4), (22.5, -79.2), (21.1, -75.8), (20.2, -74.2),
            (19.9, -77.6), (20.8, -78.8), (21.8, -80.5), (22.1, -83.8)
        ],
        [
            (18.3, -74.4), (19.9, -72.8), (19.7, -70.6), (18.6, -68.4), (18.2, -70.5), (17.9, -71.7)
        ],
        // 2. South America
        [
            (11.3, -74.2), (12.2, -71.6), (10.7, -68.0), (10.6, -62.2), (8.6, -60.0),
            (6.2, -57.2), (4.8, -52.2), (1.8, -50.0), (-0.8, -48.2), (-2.6, -44.2),
            (-3.7, -38.5), (-5.8, -35.2), (-8.1, -34.9), (-13.0, -38.5), (-18.0, -39.5),
            (-22.9, -42.0), (-23.9, -46.3), (-27.6, -48.5), (-32.1, -52.1), (-34.9, -54.9),
            (-35.5, -57.2), (-38.0, -57.5), (-41.0, -63.0), (-42.8, -64.5), (-46.0, -67.5),
            (-49.3, -67.7), (-52.4, -68.5), (-54.8, -65.5), (-55.4, -68.8), (-53.2, -73.5),
            (-49.0, -75.4), (-43.5, -74.2), (-37.2, -73.6), (-33.0, -71.6), (-27.0, -70.8),
            (-23.5, -70.5), (-18.4, -70.4), (-15.2, -75.2), (-12.0, -77.1), (-8.1, -79.1),
            (-5.1, -81.1), (-2.2, -80.9), (0.9, -79.8), (4.0, -77.4), (7.6, -77.8),
            (9.4, -75.8)
        ],
        // 3. Great Britain (Detailed Northampton, London, Somerset, Yorkshire, Dundee & Highlands)
        [
            (50.07, -5.70), (50.25, -3.78), (50.62, -2.45), (50.78, -1.08), (50.76, 0.28),
            (51.13, 1.38), (51.38, 1.44), (51.48, 0.58), (51.85, 1.28), (52.48, 1.76),
            (52.96, 1.15), (52.92, 0.12), (53.58, 0.10), (54.12, -0.14), (54.65, -1.18),
            (55.58, -1.65), (55.98, -2.55), (56.34, -2.78), (56.72, -2.45), (57.68, -1.82),
            (57.62, -3.85), (58.64, -3.05), (58.60, -5.00), (57.85, -5.75), (57.15, -5.85),
            (56.45, -5.58), (55.35, -5.60), (55.85, -4.85), (54.98, -5.12), (54.72, -4.40),
            (54.82, -3.55), (54.15, -3.25), (53.42, -3.06), (53.32, -4.55), (52.80, -4.75),
            (52.42, -4.10), (51.88, -5.28), (51.62, -4.98), (51.55, -3.85), (51.45, -2.95),
            (51.20, -3.55), (51.02, -4.55), (50.45, -5.05)
        ],
        // Ireland
        [
            (51.48, -9.82), (51.88, -8.25), (52.20, -6.38), (53.34, -6.08), (54.10, -6.12),
            (54.62, -5.55), (55.22, -6.18), (55.28, -7.38), (55.02, -8.45), (54.25, -8.65),
            (54.22, -10.02), (53.40, -10.15), (52.68, -9.85), (52.10, -10.35)
        ],
        // Outer Hebrides (Stornoway)
        [
            (57.05, -7.45), (57.65, -7.48), (58.48, -6.25), (58.20, -6.12), (57.30, -7.18)
        ],
        // 4. Continental Europe & Scandinavia (Iberia -> France -> Low Countries -> Scandinavia -> Baltic -> Balkans -> Greece -> Italy)
        [
            // Iberian Peninsula
            (36.02, -5.60), (37.02, -8.98), (38.72, -9.45), (40.92, -8.68), (42.25, -8.86),
            (43.38, -8.42), (43.58, -5.85), (43.35, -3.02), (43.48, -1.55),
            // Atlantic & Channel France
            (44.85, -1.22), (46.15, -1.18), (47.28, -2.25), (48.05, -4.68), (48.68, -3.95),
            (48.65, -1.85), (49.68, -1.92), (49.35, -0.45), (49.95, 1.15), (50.96, 1.85),
            // Low Countries, Germany & Jutland (Denmark)
            (51.40, 3.45), (52.05, 4.22), (53.20, 5.10), (53.65, 7.25), (53.95, 8.75),
            (55.45, 8.35), (57.10, 8.62), (57.72, 10.58), (56.15, 10.60), (54.85, 9.85),
            (54.05, 10.90), (54.42, 12.65), (53.95, 14.35), (54.62, 18.55), (54.85, 20.10),
            (55.85, 21.05), (57.55, 21.75), (57.05, 24.05), (59.42, 24.55), (59.75, 28.25),
            (60.55, 28.75), (60.20, 24.85), (60.65, 21.25), (63.10, 21.55), (65.45, 25.25),
            (65.82, 24.15), (63.65, 20.10), (61.60, 17.20), (59.30, 18.25), (56.10, 15.85),
            (55.40, 12.95), (57.68, 11.88), (59.15, 10.65), (58.95, 5.65), (60.45, 5.10),
            (62.45, 6.05), (64.45, 10.65), (67.85, 14.55), (69.68, 18.85), (71.12, 25.80),
            (70.25, 31.10), (68.95, 36.85), (66.85, 41.20), (64.55, 40.50), (66.20, 44.00),
            // Eastern merger into Eurasia along Urals/Black Sea -> Mediterranean return
            (68.20, 50.00), (60.00, 48.00), (47.20, 39.20), (46.10, 38.00), (45.20, 36.60),
            (44.50, 33.80), (46.40, 30.80), (44.20, 28.65), (42.10, 27.95), (41.02, 28.95),
            (40.55, 26.55), (40.62, 22.95), (39.15, 23.25), (37.95, 23.75), (36.45, 22.45),
            (37.05, 21.65), (38.35, 21.35), (39.65, 20.05), (40.85, 19.42), (42.45, 18.55),
            (43.52, 16.35), (45.25, 13.60), (45.65, 13.75), (45.45, 12.32), (44.45, 12.32),
            // Italian Peninsula (Adriatic -> Puglia -> Calabria -> Naples -> Rome -> Florence -> Genoa)
            (43.62, 13.52), (42.45, 14.25), (41.92, 16.15), (41.15, 16.88), (40.15, 18.48),
            (40.45, 17.20), (39.10, 17.15), (37.95, 15.85), (38.25, 15.65), (39.95, 15.70),
            (40.68, 14.52), (40.85, 14.22), (41.45, 12.65), (42.42, 11.18), (43.58, 10.28),
            (44.40, 8.92), (43.82, 7.62),
            // Côte d'Azur, Gulf of Lion & Spanish Mediterranean Coast
            (43.30, 5.38), (43.35, 3.35), (42.48, 3.15), (41.38, 2.18), (40.65, 0.55),
            (39.48, -0.32), (38.82, 0.15), (37.60, -0.75), (36.82, -2.45), (36.70, -4.42)
        ],
        // Mallorca (Inca, Mallorca — Carmina) & Menorca
        [
            (39.28, 3.05), (39.55, 2.35), (39.95, 3.18), (39.72, 3.46)
        ],
        // Corsica
        [
            (41.38, 9.18), (42.10, 8.58), (42.98, 9.42), (42.15, 9.55)
        ],
        // Sardinia
        [
            (38.90, 8.85), (39.20, 8.38), (40.85, 8.22), (41.22, 9.42), (40.15, 9.72), (39.15, 9.55)
        ],
        // Sicily
        [
            (36.68, 15.10), (37.15, 13.55), (37.80, 12.45), (38.18, 13.35), (38.26, 15.62), (37.50, 15.12)
        ],
        // Crete & Cyprus
        [
            (35.25, 23.55), (35.55, 24.10), (35.35, 25.25), (35.18, 26.28), (34.95, 24.85)
        ],
        [
            (34.65, 32.40), (35.15, 33.35), (35.65, 34.55), (34.95, 34.05), (34.58, 33.00)
        ],
        // 5. Africa
        [
            (35.80, -5.85), (35.95, -0.65), (36.82, 3.08), (37.05, 7.80), (37.28, 10.05),
            (35.80, 10.95), (33.50, 11.15), (32.88, 13.25), (30.85, 19.95), (32.85, 21.85),
            (31.25, 29.95), (31.52, 31.85), (31.20, 32.35), (29.95, 32.55), (27.25, 33.85),
            (22.05, 36.85), (18.25, 38.85), (15.60, 39.48), (12.65, 43.35), (11.55, 43.15),
            (10.55, 45.15), (11.95, 51.25), (8.25, 50.10), (2.05, 45.35), (-1.85, 41.35),
            (-4.05, 39.68), (-6.85, 39.32), (-10.45, 40.45), (-15.05, 40.72), (-19.85, 34.88),
            (-23.85, 35.52), (-26.05, 32.65), (-29.85, 31.05), (-33.05, 27.92), (-34.05, 25.62),
            (-34.82, 20.02), (-34.25, 18.45), (-32.85, 17.92), (-28.65, 16.45), (-22.95, 14.48),
            (-17.25, 11.78), (-12.35, 13.55), (-8.82, 13.22), (-5.85, 12.20), (-0.75, 8.78),
            (3.95, 9.68), (4.45, 7.15), (6.42, 3.42), (5.55, -0.20), (4.78, -2.05),
            (5.25, -4.02), (4.38, -7.72), (6.32, -10.82), (8.48, -13.28), (11.85, -15.65),
            (14.72, -17.52), (18.10, -16.05), (20.92, -17.05), (24.55, -15.05), (27.95, -12.92),
            (30.45, -9.65), (33.58, -7.65)
        ],
        // Madagascar
        [
            (-25.55, 45.15), (-23.35, 43.65), (-19.85, 44.52), (-15.72, 46.32),
            (-12.02, 49.28), (-15.45, 50.45), (-19.95, 48.82), (-24.98, 47.05)
        ],
        // 6. Eurasia, Middle East, India, Southeast Asia, China, Korea & Siberia
        [
            // Anatolia & Levant
            (41.05, 29.08), (42.02, 35.15), (41.05, 39.75), (41.65, 41.65), (44.60, 37.90),
            (47.20, 39.20), (60.00, 48.00), (68.20, 50.00), (69.50, 60.50), (72.80, 70.20),
            (73.50, 81.50), (76.20, 96.50), (77.60, 104.50), (73.80, 114.00), (72.20, 128.50),
            (71.20, 139.50), (70.40, 158.00), (69.20, 170.50), (66.20, 179.40), (64.40, 173.20),
            (62.20, 179.00), (60.20, 165.50), (56.20, 163.20), (51.00, 156.80), (54.50, 155.60),
            (59.40, 154.00), (59.50, 143.20), (54.60, 137.00), (52.50, 141.20), (47.50, 139.00),
            (43.10, 131.90),
            // Korean Peninsula
            (42.10, 130.40), (39.80, 127.80), (37.50, 129.20), (35.15, 129.08), (34.65, 126.35),
            (37.45, 126.55), (38.65, 125.15), (39.85, 124.35),
            // Bohai, Shandong, East & South China Coast (Shanghai, Xiamen, Hong Kong)
            (38.90, 121.60), (40.65, 122.15), (39.10, 117.85), (37.80, 119.20), (37.45, 122.65),
            (36.05, 120.38), (34.25, 120.25), (31.25, 121.85), (29.95, 122.05), (27.85, 120.95),
            (25.95, 119.65), (24.48, 118.12), (23.25, 116.75), (22.30, 114.20), (21.50, 111.20),
            (20.25, 109.95), (21.45, 108.55),
            // Vietnam, Cambodia, Thailand & Malay Peninsula
            (20.80, 106.75), (18.25, 106.10), (16.05, 108.25), (12.25, 109.25), (10.35, 107.10),
            (8.65, 104.80), (10.55, 103.50), (13.35, 100.60), (9.20, 99.35), (6.20, 102.25),
            (3.80, 103.40), (1.35, 103.85), (3.10, 101.35), (5.40, 100.25), (8.10, 98.30),
            (12.50, 98.55), (16.45, 97.60), (16.00, 94.30), (19.50, 93.50), (22.25, 91.80),
            // India & Bay of Bengal
            (21.80, 88.50), (19.80, 85.85), (17.70, 83.30), (15.85, 80.55), (13.08, 80.28),
            (10.30, 79.85), (8.08, 77.55), (9.95, 76.25), (12.90, 74.85), (15.45, 73.80),
            (18.95, 72.82), (21.15, 72.65), (20.75, 70.40), (22.45, 69.05), (23.65, 68.45),
            // Pakistan, Iran, Persian Gulf & Arabian Peninsula
            (24.85, 67.02), (25.20, 62.30), (25.35, 59.80), (27.10, 56.35), (29.95, 49.55),
            (29.35, 48.00), (26.25, 50.20), (24.45, 54.40), (26.20, 56.35), (22.55, 59.80),
            (17.02, 54.15), (14.55, 49.15), (12.78, 45.02), (12.68, 43.48), (15.55, 42.70),
            (21.50, 39.15), (27.95, 34.45), (29.50, 34.95),
            // Eastern Mediterranean Coast
            (31.50, 34.45), (33.90, 35.50), (36.20, 35.95), (36.85, 30.70), (36.95, 27.40),
            (38.42, 27.12), (40.02, 26.20)
        ],
        // Sri Lanka
        [
            (5.95, 80.55), (7.65, 79.80), (9.80, 80.20), (8.55, 81.25), (6.80, 81.82)
        ],
        // 7. Japan Archipelago (Hokkaido, Honshu, Shikoku, Kyushu — Osaka, Wakayama, Kurashiki, Tokyo)
        // Hokkaido
        [
            (41.45, 140.10), (42.35, 139.85), (43.30, 140.45), (45.45, 141.68),
            (44.10, 145.15), (43.35, 145.75), (42.02, 143.18), (42.35, 140.95)
        ],
        // Honshu
        [
            (33.98, 130.92), (34.45, 131.40), (35.52, 133.25), (35.68, 135.25),
            (37.45, 137.25), (37.92, 139.05), (39.72, 140.05), (41.25, 140.38),
            (41.52, 140.92), (40.55, 141.60), (39.65, 142.05), (38.30, 141.05),
            (36.40, 140.62), (35.72, 140.85), (35.15, 139.85), (35.62, 139.78),
            (34.95, 138.95), (34.62, 138.20), (34.65, 136.95), (33.45, 135.78),
            (34.25, 135.15), (34.68, 135.48), (34.48, 133.82), (34.02, 131.85)
        ],
        // Shikoku
        [
            (32.78, 132.95), (33.42, 132.25), (34.28, 133.65), (34.20, 134.65), (33.28, 134.18)
        ],
        // Kyushu
        [
            (31.05, 130.68), (32.05, 130.15), (33.25, 129.62), (33.92, 130.88),
            (33.25, 131.75), (31.85, 131.45)
        ],
        // Sakhalin
        [
            (46.05, 142.05), (49.20, 142.10), (54.25, 142.65), (51.50, 143.60), (46.60, 143.45)
        ],
        // Taiwan
        [
            (21.95, 120.82), (23.60, 120.15), (25.25, 121.55), (24.00, 121.65), (22.65, 121.05)
        ],
        // Philippines (Luzon & Mindanao)
        [
            (12.60, 124.05), (14.55, 120.95), (16.10, 119.85), (18.52, 120.85),
            (18.35, 122.20), (15.10, 121.65), (13.40, 123.65)
        ],
        [
            (6.05, 125.25), (7.15, 122.05), (8.65, 123.35), (9.78, 125.55), (7.25, 126.55)
        ],
        // Maritime Southeast Asia (Sumatra, Java, Borneo, Sulawesi, New Guinea)
        [
            (5.55, 95.32), (3.65, 98.85), (0.55, 103.35), (-3.05, 105.85), (-5.92, 105.82),
            (-5.45, 104.25), (-0.95, 100.35), (2.45, 97.65)
        ],
        [
            (-6.05, 105.95), (-6.85, 110.45), (-7.25, 112.78), (-8.15, 114.42),
            (-8.55, 111.85), (-7.75, 108.55)
        ],
        [
            (-3.45, 114.55), (-1.25, 109.45), (1.85, 109.65), (4.95, 114.95), (6.95, 116.85),
            (5.25, 119.15), (1.15, 118.85), (-1.35, 116.85), (-3.65, 116.15)
        ],
        [
            (-5.45, 119.45), (-1.15, 119.35), (0.85, 120.65), (1.55, 125.15),
            (-0.85, 123.35), (-4.45, 122.55), (-3.45, 120.35)
        ],
        [
            (-0.85, 131.25), (-2.45, 140.65), (-6.45, 147.85), (-10.45, 150.65),
            (-9.45, 147.15), (-8.25, 141.25), (-8.15, 137.85), (-4.25, 134.55)
        ],
        // 8. Australia, Tasmania & New Zealand
        [
            (-10.75, 142.52), (-14.55, 144.85), (-19.25, 146.85), (-23.45, 150.85),
            (-27.45, 153.15), (-33.86, 151.22), (-37.65, 149.85), (-38.85, 146.35),
            (-38.35, 141.65), (-35.15, 138.52), (-34.85, 135.85), (-32.15, 133.65),
            (-31.65, 129.05), (-33.85, 121.95), (-35.02, 117.88), (-34.25, 115.05),
            (-31.95, 115.75), (-27.65, 114.15), (-21.85, 114.12), (-20.25, 118.65),
            (-17.95, 122.22), (-14.25, 126.15), (-12.45, 130.85), (-11.45, 132.85),
            (-12.25, 136.85), (-15.85, 137.25), (-17.55, 140.85), (-14.15, 141.62)
        ],
        // Tasmania
        [
            (-40.75, 144.75), (-41.05, 148.25), (-43.25, 147.85), (-43.55, 146.05), (-42.15, 145.25)
        ],
        // New Zealand (North Island & South Island)
        [
            (-34.45, 172.75), (-36.85, 174.85), (-37.65, 178.45), (-39.55, 177.05),
            (-41.35, 175.25), (-41.25, 174.75), (-39.35, 173.85), (-36.95, 174.45)
        ],
        [
            (-40.55, 172.75), (-41.55, 174.05), (-43.65, 172.85), (-45.85, 170.65),
            (-46.65, 168.35), (-45.75, 166.55), (-43.55, 169.55), (-41.75, 171.55)
        ]
    ]

    // Great Lakes & Caspian Sea carved inside continental landmasses
    private static let inlandWaterPolygons: [[(Double, Double)]] = [
        // Lake Superior
        [
            (46.75, -92.10), (48.05, -89.55), (48.85, -87.55), (47.55, -84.85),
            (46.55, -84.55), (46.55, -88.45), (46.75, -90.85)
        ],
        // Lake Michigan
        [
            (41.65, -87.45), (42.55, -87.82), (44.55, -87.52), (45.95, -85.85),
            (45.75, -84.85), (43.85, -86.45), (41.85, -86.65)
        ],
        // Lake Huron
        [
            (43.05, -82.42), (44.55, -83.35), (45.95, -84.25), (46.15, -82.25),
            (45.15, -80.15), (44.45, -81.45)
        ],
        // Lake Erie & Lake Ontario (Buffalo / Toronto / Mississauga)
        [
            (41.65, -83.45), (42.15, -82.25), (42.88, -78.92), (42.25, -79.75), (41.45, -82.15)
        ],
        [
            (43.25, -79.85), (43.68, -79.35), (44.05, -76.45), (43.45, -76.25), (43.22, -78.85)
        ],
        // Caspian Sea
        [
            (46.85, 48.25), (46.55, 51.85), (44.25, 51.25), (41.25, 52.85),
            (37.25, 53.95), (36.85, 50.85), (38.85, 48.85), (40.45, 49.95), (43.05, 47.55)
        ]
    ]
}

// MARK: - 100% Offline Metal-Backed SceneKit 3D Globe Bridge (NSViewRepresentable)

private struct SpatialGlobeSceneRepresentable: NSViewRepresentable {
    let routeSignature: String
    let waypoints: [ShipmentWaypoint]
    let selectedWaypointIndex: Int?
    let isCommissionedItem: Bool
    let isDarkTheme: Bool
    let focusRequest: GlobeCameraFocusRequest
    let onSelectWaypoint: (Int) -> Void

    fileprivate static let decorativeBitMask: Int = 1 << 0
    fileprivate static let waypointHitBitMask: Int = 1 << 3

    final class Coordinator: NSObject {
        var onSelectWaypoint: (Int) -> Void
        var lastAppliedThemeIsDark: Bool?
        var lastRouteSignature: String = ""
        var lastSelectedWaypointIndex: Int?
        var lastFocusRequest = GlobeCameraFocusRequest(kind: .routeOverview, token: -1)

        weak var scnView: SCNView?
        weak var globeMaterial: SCNMaterial?
        weak var astrolabeRingMaterial: SCNMaterial?
        weak var cameraNode: SCNNode?
        weak var keyLightNode: SCNNode?
        weak var fillLightNode: SCNNode?
        weak var rimLightNode: SCNNode?
        weak var ambientLightNode: SCNNode?
        weak var routeRootNode: SCNNode?

        var waypointNodes: [Int: WaypointBeaconAssembly] = [:]

        struct WaypointBeaconAssembly {
            weak var rootNode: SCNNode?
            weak var pinSphere: SCNSphere?
            weak var pinMaterial: SCNMaterial?
            weak var collarTorus: SCNTorus?
            weak var collarMaterial: SCNMaterial?
            weak var selectionHaloNode: SCNNode?
            let isCompleted: Bool
        }

        init(onSelectWaypoint: @escaping (Int) -> Void) {
            self.onSelectWaypoint = onSelectWaypoint
        }

        @objc func handleGlobeClick(_ recognizer: NSClickGestureRecognizer) {
            guard recognizer.state == .ended, let scnView = scnView else { return }
            let clickPoint = recognizer.location(in: scnView)
            let hits = scnView.hitTest(
                clickPoint,
                options: [
                    SCNHitTestOption.categoryBitMask: NSNumber(value: SpatialGlobeSceneRepresentable.waypointHitBitMask),
                    SCNHitTestOption.searchMode: NSNumber(value: SCNHitTestSearchMode.all.rawValue),
                    SCNHitTestOption.ignoreHiddenNodes: NSNumber(value: true)
                ]
            )

            for hit in hits {
                var cursor: SCNNode? = hit.node
                while let node = cursor {
                    if let name = node.name, name.hasPrefix("waypoint_"),
                       let idx = Int(name.dropFirst("waypoint_".count)) {
                        DispatchQueue.main.async { [weak self] in
                            AtelierHaptics.drawerTransition()
                            self?.onSelectWaypoint(idx)
                        }
                        return
                    }
                    cursor = node.parent
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectWaypoint: onSelectWaypoint)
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
        scnView.defaultCameraController.maximumVerticalAngle = 76.0
        scnView.defaultCameraController.minimumVerticalAngle = -72.0
        scnView.defaultCameraController.target = SCNVector3(0, 0, 0)
        scnView.autoenablesDefaultLighting = false
        scnView.backgroundColor = .clear
        scnView.isJitteringEnabled = true
        scnView.loops = true
        scnView.isPlaying = true

        let clickRecognizer = NSClickGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleGlobeClick(_:))
        )
        clickRecognizer.buttonMask = 0x1
        scnView.addGestureRecognizer(clickRecognizer)

        context.coordinator.scnView = scnView
        buildBaseGlobeScene(into: scnView, coordinator: context.coordinator)
        applyThemeAndMaterials(isDark: isDarkTheme, coordinator: context.coordinator, animated: false)
        rebuildRouteGeometry(coordinator: context.coordinator)
        context.coordinator.lastFocusRequest = focusRequest
        focusCamera(on: scnView, coordinator: context.coordinator, animated: false)

        return scnView
    }

    func updateNSView(_ scnView: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelectWaypoint = onSelectWaypoint
        coordinator.scnView = scnView

        let themeChanged = (coordinator.lastAppliedThemeIsDark != isDarkTheme)
        if themeChanged {
            applyThemeAndMaterials(isDark: isDarkTheme, coordinator: coordinator, animated: true)
        }

        let fullSignature = "\(routeSignature)|\(isDarkTheme ? "dark" : "light")"
        if coordinator.lastRouteSignature != fullSignature {
            coordinator.lastRouteSignature = fullSignature
            rebuildRouteGeometry(coordinator: coordinator)
        } else if coordinator.lastSelectedWaypointIndex != selectedWaypointIndex {
            coordinator.lastSelectedWaypointIndex = selectedWaypointIndex
            updateSelectedBeaconHighlight(coordinator: coordinator, animated: true)
        }

        if coordinator.lastFocusRequest != focusRequest {
            coordinator.lastFocusRequest = focusRequest
            focusCamera(on: scnView, coordinator: coordinator, animated: true)
        }
    }

    // MARK: - Scene Construction

    private func buildBaseGlobeScene(into scnView: SCNView, coordinator: Coordinator) {
        let scene = SCNScene()

        // Studio Camera Rig
        let camera = SCNCamera()
        camera.fieldOfView = 34.0
        camera.zNear = 0.08
        camera.zFar = 40.0
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false

        let camNode = SCNNode()
        camNode.name = "spatialJourneysCamera"
        camNode.camera = camera
        let initialDir = AtelierGlobeMath.unitVector(lat: 38.0, lon: -38.0)
        camNode.simdPosition = initialDir * 2.85
        camNode.simdLook(at: .zero, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
        scene.rootNode.addChildNode(camNode)
        coordinator.cameraNode = camNode

        // Honed Marble & Brushed Gold Sphere (R = 1.0)
        let sphere = SCNSphere(radius: CGFloat(AtelierGlobeMath.sphereRadius))
        sphere.segmentCount = 96
        let globeMat = SCNMaterial()
        globeMat.lightingModel = .physicallyBased
        globeMat.diffuse.mipFilter = .linear
        globeMat.diffuse.minificationFilter = .linear
        globeMat.diffuse.magnificationFilter = .linear
        globeMat.diffuse.maxAnisotropy = 8.0
        globeMat.diffuse.wrapS = .repeat
        globeMat.diffuse.wrapT = .clamp
        globeMat.roughness.contents = NSNumber(value: 0.64)
        globeMat.metalness.contents = NSNumber(value: 0.06)
        globeMat.fresnelExponent = 2.5
        sphere.materials = [globeMat]
        coordinator.globeMaterial = globeMat

        let globeNode = SCNNode(geometry: sphere)
        globeNode.name = "honedMarbleGlobe"
        globeNode.categoryBitMask = Self.decorativeBitMask
        scene.rootNode.addChildNode(globeNode)

        // Subtle Architectural Brass Equatorial Astrolabe Ring (R = 1.038)
        let astrolabeRing = SCNTorus(ringRadius: 1.038, pipeRadius: 0.0018)
        astrolabeRing.ringSegmentCount = 128
        astrolabeRing.pipeSegmentCount = 16
        let ringMat = SCNMaterial()
        ringMat.lightingModel = .physicallyBased
        ringMat.metalness.contents = NSNumber(value: 0.88)
        ringMat.roughness.contents = NSNumber(value: 0.28)
        astrolabeRing.materials = [ringMat]
        coordinator.astrolabeRingMaterial = ringMat

        let ringNode = SCNNode(geometry: astrolabeRing)
        ringNode.categoryBitMask = Self.decorativeBitMask
        ringNode.opacity = 0.55
        scene.rootNode.addChildNode(ringNode)

        // Route & Beacons Container
        let routeRoot = SCNNode()
        routeRoot.name = "geodesicRouteRoot"
        scene.rootNode.addChildNode(routeRoot)
        coordinator.routeRootNode = routeRoot

        // 3-Point Architectural Studio Lighting + Ambient Bounce
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.castsShadow = false
        let keyNode = SCNNode()
        keyNode.light = keyLight
        keyNode.simdEulerAngles = SIMD3<Float>(-0.52, 0.58, 0.0)
        scene.rootNode.addChildNode(keyNode)
        coordinator.keyLightNode = keyNode

        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.castsShadow = false
        let fillNode = SCNNode()
        fillNode.light = fillLight
        fillNode.simdEulerAngles = SIMD3<Float>(0.24, -1.15, 0.0)
        scene.rootNode.addChildNode(fillNode)
        coordinator.fillLightNode = fillNode

        let rimLight = SCNLight()
        rimLight.type = .directional
        rimLight.castsShadow = false
        let rimNode = SCNNode()
        rimNode.light = rimLight
        rimNode.simdEulerAngles = SIMD3<Float>(-0.40, 2.65, 0.0)
        scene.rootNode.addChildNode(rimNode)
        coordinator.rimLightNode = rimNode

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        scene.rootNode.addChildNode(ambientNode)
        coordinator.ambientLightNode = ambientNode

        scnView.scene = scene
        scnView.pointOfView = camNode
    }

    private func applyThemeAndMaterials(isDark: Bool, coordinator: Coordinator, animated: Bool) {
        coordinator.lastAppliedThemeIsDark = isDark
        let texture = AtelierCartographicAtlas.equirectangularTexture(isDark: isDark)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.32 : 0.0

        if let globeMat = coordinator.globeMaterial {
            globeMat.diffuse.contents = texture
            globeMat.roughness.contents = NSNumber(value: isDark ? 0.58 : 0.66)
            globeMat.metalness.contents = NSNumber(value: isDark ? 0.08 : 0.04)
            globeMat.emission.contents = isDark
                ? NSColor(calibratedRed: 0.04, green: 0.045, blue: 0.055, alpha: 1.0)
                : NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.018, alpha: 1.0)
        }

        if let ringMat = coordinator.astrolabeRingMaterial {
            let goldDiffuse = isDark
                ? NSColor(calibratedRed: 0.83, green: 0.69, blue: 0.42, alpha: 1.0)
                : NSColor(calibratedRed: 0.62, green: 0.49, blue: 0.25, alpha: 1.0)
            ringMat.diffuse.contents = goldDiffuse
            ringMat.emission.contents = goldDiffuse.withAlphaComponent(isDark ? 0.22 : 0.10)
        }

        if let key = coordinator.keyLightNode?.light {
            key.color = NSColor(calibratedRed: 1.0, green: 0.985, blue: 0.955, alpha: 1.0)
            key.intensity = isDark ? 980 : 1050
        }
        if let fill = coordinator.fillLightNode?.light {
            fill.color = isDark
                ? NSColor(calibratedRed: 0.72, green: 0.78, blue: 0.90, alpha: 1.0)
                : NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.92, alpha: 1.0)
            fill.intensity = isDark ? 420 : 560
        }
        if let rim = coordinator.rimLightNode?.light {
            rim.color = NSColor(calibratedRed: 0.88, green: 0.74, blue: 0.46, alpha: 1.0)
            rim.intensity = isDark ? 680 : 420
        }
        if let ambient = coordinator.ambientLightNode?.light {
            ambient.color = isDark
                ? NSColor(calibratedRed: 0.74, green: 0.76, blue: 0.82, alpha: 1.0)
                : NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.95, alpha: 1.0)
            ambient.intensity = isDark ? 480 : 620
        }

        SCNTransaction.commit()
    }

    // MARK: - Geodesic 24k Gold Arcs, Active Frontier Parcel Glint & Waypoint Beacons

    private func rebuildRouteGeometry(coordinator: Coordinator) {
        guard let routeRoot = coordinator.routeRootNode else { return }
        for child in routeRoot.childNodes {
            child.removeAllActions()
            child.removeFromParentNode()
        }
        coordinator.waypointNodes.removeAll()
        coordinator.lastSelectedWaypointIndex = selectedWaypointIndex

        guard !waypoints.isEmpty else { return }

        // Calibrated 24k Champagne Gold Materials
        let solidGoldMat = makeGoldMaterial(isDark: isDarkTheme, isSolidCompleted: true)
        let upcomingGoldMat = makeGoldMaterial(isDark: isDarkTheme, isSolidCompleted: false)

        // Identify the active frontier hop (first hop where w[i] -> w[i+1] is not yet completed)
        var frontierHopPoints: [SIMD3<Float>]?
        var firstCommissionedOriginPos: SIMD3<Float>?

        if waypoints.count >= 2 {
            for hopIdx in 0..<(waypoints.count - 1) {
                let startWP = waypoints[hopIdx]
                let endWP = waypoints[hopIdx + 1]
                let arcPts = AtelierGlobeMath.elevatedArcPoints(
                    from: startWP.coord,
                    to: endWP.coord,
                    radius: AtelierGlobeMath.sphereRadius,
                    segments: AtelierGlobeMath.arcSampleSegments
                )

                let isCompletedHop = startWP.isCompleted && endWP.isCompleted
                let isFrontierHop = startWP.isCompleted && !endWP.isCompleted

                if isFrontierHop && frontierHopPoints == nil {
                    frontierHopPoints = arcPts
                } else if hopIdx == 0 && !startWP.isCompleted && isCommissionedItem {
                    firstCommissionedOriginPos = arcPts.first
                }

                let tubeRadius: CGFloat = isCompletedHop ? 0.0052 : 0.0042

                for segIdx in 0..<(arcPts.count - 1) {
                    // Completed hops render solid luminous gold; upcoming / MTO hops render dashed translucent gold
                    if !isCompletedHop && (segIdx % 2 == 1) {
                        continue
                    }

                    let pA = arcPts[segIdx]
                    let pB = arcPts[segIdx + 1]
                    guard let xform = AtelierGlobeMath.cylinderTransform(from: pA, to: pB) else {
                        continue
                    }

                    // Slight overlap (+6%) avoids seam micro-gaps along curved arcs
                    let cyl = SCNCylinder(radius: tubeRadius, height: CGFloat(xform.length * 1.06))
                    cyl.radialSegmentCount = 12
                    cyl.materials = [isCompletedHop ? solidGoldMat : upcomingGoldMat]

                    let segNode = SCNNode(geometry: cyl)
                    segNode.categoryBitMask = Self.decorativeBitMask
                    segNode.simdPosition = xform.midpoint
                    segNode.simdOrientation = xform.orientation
                    if !isCompletedHop {
                        segNode.opacity = isFrontierHop ? 0.72 : 0.48
                    }
                    routeRoot.addChildNode(segNode)
                }
            }
        }

        // Animated 24k Gold Parcel Glint at Active Frontier (or pulsing benchroom glint for MTO commissions)
        if let frontierPts = frontierHopPoints, frontierPts.count >= 2 {
            let glintNode = makeAnimatedParcelGlintNode(isDark: isDarkTheme)
            glintNode.simdPosition = frontierPts[0]
            routeRoot.addChildNode(glintNode)

            let totalDuration: TimeInterval = 3.4
            let stepDuration = totalDuration / Double(frontierPts.count - 1)
            var moveSteps: [SCNAction] = []
            moveSteps.reserveCapacity(frontierPts.count + 2)
            moveSteps.append(SCNAction.move(to: SCNVector3(
                CGFloat(frontierPts[0].x),
                CGFloat(frontierPts[0].y),
                CGFloat(frontierPts[0].z)
            ), duration: 0.0))
            moveSteps.append(SCNAction.fadeIn(duration: 0.18))
            for idx in 1..<frontierPts.count {
                let pt = frontierPts[idx]
                moveSteps.append(SCNAction.move(to: SCNVector3(
                    CGFloat(pt.x),
                    CGFloat(pt.y),
                    CGFloat(pt.z)
                ), duration: stepDuration))
            }
            moveSteps.append(SCNAction.fadeOut(duration: 0.25))
            moveSteps.append(SCNAction.wait(duration: 0.20))
            glintNode.runAction(SCNAction.repeatForever(SCNAction.sequence(moveSteps)), forKey: "frontierGlintFlight")
        } else if let originPos = firstCommissionedOriginPos ?? (waypoints.count == 1 ? AtelierGlobeMath.surfacePosition(for: waypoints[0].coord) : nil) {
            let glintNode = makeAnimatedParcelGlintNode(isDark: isDarkTheme)
            glintNode.simdPosition = originPos * 1.014
            routeRoot.addChildNode(glintNode)
        }

        // Clickable 3D Gold Beacon Nodes at Every Waypoint
        for (idx, wp) in waypoints.enumerated() {
            let isSelected = (selectedWaypointIndex == idx)
            let assembly = buildWaypointBeaconNode(
                index: idx,
                waypoint: wp,
                isSelected: isSelected,
                isDark: isDarkTheme
            )
            if let root = assembly.rootNode {
                routeRoot.addChildNode(root)
            }
            coordinator.waypointNodes[idx] = assembly
        }
    }

    private func makeGoldMaterial(isDark: Bool, isSolidCompleted: Bool) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        let baseGold = isDark
            ? NSColor(calibratedRed: 0.92, green: 0.76, blue: 0.44, alpha: 1.0)
            : NSColor(calibratedRed: 0.72, green: 0.55, blue: 0.24, alpha: 1.0)
        let emissiveGold = isDark
            ? NSColor(calibratedRed: 0.88, green: 0.69, blue: 0.34, alpha: 1.0)
            : NSColor(calibratedRed: 0.68, green: 0.51, blue: 0.20, alpha: 1.0)

        mat.diffuse.contents = baseGold
        mat.metalness.contents = NSNumber(value: isSolidCompleted ? 0.86 : 0.68)
        mat.roughness.contents = NSNumber(value: isSolidCompleted ? 0.20 : 0.34)
        mat.emission.contents = isSolidCompleted
            ? emissiveGold
            : emissiveGold.withAlphaComponent(0.35)
        mat.emission.intensity = isSolidCompleted ? (isDark ? 0.72 : 0.42) : 0.22
        return mat
    }

    private func makeAnimatedParcelGlintNode(isDark: Bool) -> SCNNode {
        let container = SCNNode()
        container.name = "activeParcelGlint"
        container.categoryBitMask = Self.decorativeBitMask

        let core = SCNSphere(radius: 0.0135)
        core.segmentCount = 24
        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.91, blue: 0.66, alpha: 1.0)
        core.materials = [coreMat]
        let coreNode = SCNNode(geometry: core)
        coreNode.categoryBitMask = Self.decorativeBitMask
        container.addChildNode(coreNode)

        let halo = SCNSphere(radius: 0.028)
        halo.segmentCount = 24
        let haloMat = SCNMaterial()
        haloMat.lightingModel = .constant
        haloMat.diffuse.contents = NSColor(
            calibratedRed: 0.94,
            green: 0.76,
            blue: 0.40,
            alpha: isDark ? 0.36 : 0.28
        )
        haloMat.writesToDepthBuffer = false
        haloMat.blendMode = .alpha
        halo.materials = [haloMat]
        let haloNode = SCNNode(geometry: halo)
        haloNode.categoryBitMask = Self.decorativeBitMask
        let pulse = SCNAction.repeatForever(SCNAction.sequence([
            SCNAction.scale(to: 1.38, duration: 0.75),
            SCNAction.scale(to: 0.86, duration: 0.75)
        ]))
        haloNode.runAction(pulse, forKey: "glintHaloPulse")
        container.addChildNode(haloNode)

        return container
    }

    private func buildWaypointBeaconNode(
        index: Int,
        waypoint: ShipmentWaypoint,
        isSelected: Bool,
        isDark: Bool
    ) -> Coordinator.WaypointBeaconAssembly {
        let unitNormal = AtelierGlobeMath.unitVector(lat: waypoint.coord.lat, lon: waypoint.coord.lon)
        let surfacePos = unitNormal * (AtelierGlobeMath.sphereRadius + 0.003)

        let beaconRoot = SCNNode()
        beaconRoot.name = "waypoint_\(index)"
        beaconRoot.simdPosition = surfacePos
        beaconRoot.simdOrientation = AtelierGlobeMath.surfaceTangentOrientation(normal: unitNormal)
        beaconRoot.categoryBitMask = Self.waypointHitBitMask

        // 1. Tangent Brushed Gold Registration Collar Ring
        let collar = SCNTorus(
            ringRadius: isSelected ? 0.028 : 0.019,
            pipeRadius: isSelected ? 0.0032 : 0.0022
        )
        collar.ringSegmentCount = 36
        collar.pipeSegmentCount = 12
        let collarMat = makeGoldMaterial(isDark: isDark, isSolidCompleted: waypoint.isCompleted || isSelected)
        collar.materials = [collarMat]
        let collarNode = SCNNode(geometry: collar)
        collarNode.name = "waypoint_\(index)"
        collarNode.categoryBitMask = Self.waypointHitBitMask
        beaconRoot.addChildNode(collarNode)

        // 2. Vertical Gold Stem + Pinhead Sphere
        let stem = SCNCylinder(radius: 0.0022, height: 0.024)
        stem.radialSegmentCount = 10
        stem.materials = [collarMat]
        let stemNode = SCNNode(geometry: stem)
        stemNode.simdPosition = SIMD3<Float>(0, 0.012, 0)
        stemNode.categoryBitMask = Self.decorativeBitMask
        beaconRoot.addChildNode(stemNode)

        let pinSphere = SCNSphere(radius: isSelected ? 0.0155 : 0.0115)
        pinSphere.segmentCount = 24
        let pinMat = makeGoldMaterial(isDark: isDark, isSolidCompleted: waypoint.isCompleted || isSelected)
        if isSelected {
            pinMat.emission.contents = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.52, alpha: 1.0)
            pinMat.emission.intensity = isDark ? 0.95 : 0.65
        }
        pinSphere.materials = [pinMat]
        let pinNode = SCNNode(geometry: pinSphere)
        pinNode.name = "waypoint_\(index)"
        pinNode.simdPosition = SIMD3<Float>(0, 0.024, 0)
        pinNode.categoryBitMask = Self.waypointHitBitMask
        beaconRoot.addChildNode(pinNode)

        // 3. Pulsing Selection Halo Ring
        let selHalo = SCNTorus(ringRadius: 0.042, pipeRadius: 0.0018)
        selHalo.ringSegmentCount = 40
        selHalo.pipeSegmentCount = 10
        let selHaloMat = SCNMaterial()
        selHaloMat.lightingModel = .constant
        selHaloMat.diffuse.contents = NSColor(calibratedRed: 0.95, green: 0.78, blue: 0.42, alpha: 0.82)
        selHaloMat.writesToDepthBuffer = false
        selHalo.materials = [selHaloMat]
        let selHaloNode = SCNNode(geometry: selHalo)
        selHaloNode.categoryBitMask = Self.decorativeBitMask
        selHaloNode.isHidden = !isSelected
        let haloPulse = SCNAction.repeatForever(SCNAction.sequence([
            SCNAction.scale(to: 1.24, duration: 0.85),
            SCNAction.scale(to: 0.92, duration: 0.85)
        ]))
        selHaloNode.runAction(haloPulse, forKey: "selectedBeaconPulse")
        beaconRoot.addChildNode(selHaloNode)

        // 4. Generous Invisible Hit-Testing Sphere for Effortless Trackpad/Mouse Selection
        let hitSphere = SCNSphere(radius: 0.062)
        hitSphere.segmentCount = 12
        let hitMat = SCNMaterial()
        hitMat.lightingModel = .constant
        hitMat.diffuse.contents = NSColor(calibratedWhite: 1.0, alpha: 0.004)
        hitMat.writesToDepthBuffer = false
        hitSphere.materials = [hitMat]
        let hitNode = SCNNode(geometry: hitSphere)
        hitNode.name = "waypoint_\(index)"
        hitNode.simdPosition = SIMD3<Float>(0, 0.018, 0)
        hitNode.categoryBitMask = Self.waypointHitBitMask
        beaconRoot.addChildNode(hitNode)

        return Coordinator.WaypointBeaconAssembly(
            rootNode: beaconRoot,
            pinSphere: pinSphere,
            pinMaterial: pinMat,
            collarTorus: collar,
            collarMaterial: collarMat,
            selectionHaloNode: selHaloNode,
            isCompleted: waypoint.isCompleted
        )
    }

    private func updateSelectedBeaconHighlight(coordinator: Coordinator, animated: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.85 : 0.0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        for (idx, assembly) in coordinator.waypointNodes {
            let isSelected = (selectedWaypointIndex == idx)
            assembly.pinSphere?.radius = isSelected ? 0.0155 : 0.0115
            assembly.collarTorus?.ringRadius = isSelected ? 0.028 : 0.019
            assembly.collarTorus?.pipeRadius = isSelected ? 0.0032 : 0.0022
            assembly.selectionHaloNode?.isHidden = !isSelected

            if let pinMat = assembly.pinMaterial {
                if isSelected {
                    pinMat.emission.contents = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.52, alpha: 1.0)
                    pinMat.emission.intensity = isDarkTheme ? 0.95 : 0.65
                } else {
                    let fallbackGold = isDarkTheme
                        ? NSColor(calibratedRed: 0.88, green: 0.69, blue: 0.34, alpha: 1.0)
                        : NSColor(calibratedRed: 0.68, green: 0.51, blue: 0.20, alpha: 1.0)
                    pinMat.emission.contents = assembly.isCompleted ? fallbackGold : fallbackGold.withAlphaComponent(0.35)
                    pinMat.emission.intensity = assembly.isCompleted ? (isDarkTheme ? 0.72 : 0.42) : 0.22
                }
            }
        }

        SCNTransaction.commit()
    }

    // MARK: - Smooth 0.85s Spherical Camera Slerp Orbit

    private func focusCamera(on scnView: SCNView, coordinator: Coordinator, animated: Bool) {
        guard let activeCam = scnView.pointOfView ?? coordinator.cameraNode else { return }

        let targetDir: SIMD3<Float>
        let targetDist: Float

        switch focusRequest.kind {
        case .singleWaypoint(let idx) where waypoints.indices.contains(idx):
            let wp = waypoints[idx]
            targetDir = AtelierGlobeMath.unitVector(lat: wp.coord.lat, lon: wp.coord.lon)
            let currentDist = simd_length(activeCam.simdPosition)
            targetDist = (currentDist > 2.15 && currentDist < 2.85) ? currentDist : 2.52

        default:
            let overview = AtelierGlobeMath.routeOverviewCameraVector(for: waypoints)
            targetDir = overview.direction
            targetDist = overview.distance
        }

        scnView.defaultCameraController.stopInertia()
        activeCam.removeAction(forKey: "sphericalCameraSlerp")

        if !animated {
            activeCam.simdPosition = targetDir * targetDist
            activeCam.simdLook(at: .zero, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
            scnView.defaultCameraController.target = SCNVector3(0, 0, 0)
            return
        }

        let startPos = activeCam.simdPosition
        let startLen = max(simd_length(startPos), 1.8)
        let startDir = startPos / startLen
        let dotAngle = acos(min(max(simd_dot(startDir, targetDir), -1.0), 1.0))
        let pullBackArc: Float = min(0.24, dotAngle * 0.12)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.85
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        scnView.defaultCameraController.target = SCNVector3(0, 0, 0)
        SCNTransaction.commit()

        let orbitAction = SCNAction.customAction(duration: 0.85) { node, elapsedTime in
            let rawT = Float(min(max(elapsedTime / 0.85, 0.0), 1.0))
            // Smoothstep cubic ease-in-out
            let easedT = rawT * rawT * (3.0 - 2.0 * rawT)
            let dir = AtelierGlobeMath.slerpUnit(startDir, targetDir, t: easedT)
            let dist = startLen + (targetDist - startLen) * easedT + pullBackArc * sin(Float.pi * easedT)
            node.simdPosition = dir * dist
            node.simdLook(at: .zero, up: SIMD3<Float>(0, 1, 0), localFront: SIMD3<Float>(0, 0, -1))
        }
        activeCam.runAction(orbitAction, forKey: "sphericalCameraSlerp")
    }
}

// MARK: - Full-Bleed Spatial Journeys Globe View + Architectural HUD Chrome

public struct SpatialJourneysGlobeView: View {
    @ObservedObject public var store: AtelierStore
    @Environment(\.atelierPalette) private var palette

    @State private var journeysMode: SpatialJourneysMode = .dispatches
    @State private var selectedItemId: String?
    @State private var selectedWaypointIndex: Int?
    @State private var isDeliveredArchiveExpanded: Bool = false
    @State private var originsFilterQuery: String = ""
    @State private var cameraFocusRequest = GlobeCameraFocusRequest(kind: .routeOverview, token: 0)

    private let initialSelectedItemId: String?

    public init(store: AtelierStore) {
        self.store = store
        self.initialSelectedItemId = nil
    }

    public init(store: AtelierStore, initialSelectedItemId: String?) {
        self.store = store
        self.initialSelectedItemId = initialSelectedItemId
    }

    private var isSupplyChainMode: Bool {
        journeysMode == .supplyChainOrigins
    }

    // Active dispatches: In Transit first, then Commissioned (MTO / Bespoke)
    private var activeDispatchItems: [ItemRecord] {
        store.displayedItemsSource
            .filter { $0.status == .inTransit || $0.status == .commissioned }
            .sorted { lhs, rhs in
                if lhs.status != rhs.status {
                    return lhs.status == .inTransit
                }
                return lhs.updatedAtMs > rhs.updatedAtMs
            }
    }

    // Delivered archive: Owned pieces (prioritizing tracked waybills first)
    private var deliveredArchiveItems: [ItemRecord] {
        store.displayedItemsSource
            .filter { $0.status == .owned }
            .sorted { lhs, rhs in
                let lhsTracked = !lhs.shipment.orderRef.isEmpty || !lhs.shipment.tracking.isEmpty
                let rhsTracked = !rhs.shipment.orderRef.isEmpty || !rhs.shipment.tracking.isEmpty
                if lhsTracked != rhsTracked {
                    return lhsTracked && !rhsTracked
                }
                return lhs.updatedAtMs > rhs.updatedAtMs
            }
    }

    // Supply-chain origins list: All wardrobe pieces (optional quick filter)
    private var supplyChainWardrobeItems: [ItemRecord] {
        let q = originsFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = store.displayedItemsSource
        guard !q.isEmpty else { return base }
        return base.filter { item in
            let mk = store.maker(for: item)
            let ml = store.mill(for: item)
            let hay = [
                item.name,
                item.brand,
                item.material.colorName,
                item.material.fabricType.displayLabel,
                mk?.workshopCity ?? "",
                mk?.country ?? "",
                ml?.name ?? "",
                ml?.region ?? ""
            ].joined(separator: " ").lowercased()
            return hay.contains(q)
        }
    }

    private var selectedItem: ItemRecord? {
        if let id = selectedItemId,
           let match = store.displayedItemsSource.first(where: { $0.id == id }) {
            return match
        }
        if isSupplyChainMode {
            return supplyChainWardrobeItems.first ?? store.displayedItemsSource.first
        } else {
            return activeDispatchItems.first ?? deliveredArchiveItems.first
        }
    }

    private var resolvedWaypoints: [ShipmentWaypoint] {
        guard let item = selectedItem else { return [] }
        return store.resolveRouteWaypoints(for: item.id, supplyChainMode: isSupplyChainMode)
    }

    private var activeSelectedWaypointIndex: Int? {
        let wps = resolvedWaypoints
        guard !wps.isEmpty else { return nil }
        if let idx = selectedWaypointIndex, wps.indices.contains(idx) {
            return idx
        }
        return defaultWaypointIndex(in: wps)
    }

    private var routeSignature: String {
        let itemPart = selectedItem?.id ?? "none"
        let modePart = isSupplyChainMode ? "supply" : "dispatch"
        let wpPart = resolvedWaypoints
            .map { "\($0.city):\($0.isCompleted ? 1 : 0):\($0.coord.lat):\($0.coord.lon)" }
            .joined(separator: ";")
        return "\(itemPart)|\(modePart)|\(wpPart)"
    }

    public var body: some View {
        let waypoints = resolvedWaypoints
        let currentWPIndex = activeSelectedWaypointIndex

        ZStack {
            // Subtle architectural radial stone backdrop framing the Metal 3D sphere
            RadialGradient(
                colors: [
                    palette.accentGold.opacity(palette.isDark ? 0.08 : 0.06),
                    palette.canvas.opacity(0.0)
                ],
                center: .center,
                startRadius: 60,
                endRadius: 520
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Full-Bleed 100% Offline Metal-Backed 3D Marble & 24k Gold Globe
            SpatialGlobeSceneRepresentable(
                routeSignature: routeSignature,
                waypoints: waypoints,
                selectedWaypointIndex: currentWPIndex,
                isCommissionedItem: selectedItem?.status == .commissioned,
                isDarkTheme: palette.isDark,
                focusRequest: cameraFocusRequest,
                onSelectWaypoint: { tappedIdx in
                    selectWaypointAndOrbit(index: tappedIdx)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            // Spatial HUD Chrome Overlay (76pt top clearance for the global command pill)
            HStack(alignment: .top, spacing: 0) {
                floatingLeftArchitecturalStack
                    .frame(width: 330)

                Spacer(minLength: 16)

                VStack(alignment: .trailing, spacing: 0) {
                    Spacer(minLength: 16)

                    if let item = selectedItem, !waypoints.isEmpty {
                        floatingBottomRightWaypointFolioCard(
                            item: item,
                            waypoints: waypoints,
                            selectedIdx: currentWPIndex ?? 0
                        )
                        .frame(width: 360)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            .padding(.top, 76)
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            bootstrapInitialSelection()
        }
        .onChange(of: initialSelectedItemId) { _, newId in
            guard let newId = newId,
                  let target = store.displayedItemsSource.first(where: { $0.id == newId }) else { return }
            if target.status == .owned && !isSupplyChainMode {
                isDeliveredArchiveExpanded = true
            }
            selectItemAndFrameRoute(target)
        }
        .onChange(of: store.items.count) { _, _ in
            ensureValidSelectionAfterVaultMutation()
        }
    }

    // MARK: - Selection & Camera Orbit Helpers

    private func defaultWaypointIndex(in waypoints: [ShipmentWaypoint]) -> Int {
        guard !waypoints.isEmpty else { return 0 }
        // Highlight the latest completed frontier hub, or 0 if MTO/pending
        if let lastCompleted = waypoints.lastIndex(where: { $0.isCompleted }) {
            return lastCompleted
        }
        return 0
    }

    private func bootstrapInitialSelection() {
        if let explicitId = initialSelectedItemId,
           let target = store.displayedItemsSource.first(where: { $0.id == explicitId }) {
            if target.status == .owned {
                isDeliveredArchiveExpanded = true
            }
            selectedItemId = target.id
            let wps = store.resolveRouteWaypoints(for: target.id, supplyChainMode: isSupplyChainMode)
            selectedWaypointIndex = defaultWaypointIndex(in: wps)
            triggerCameraFocus(.routeOverview)
            return
        }

        if activeDispatchItems.isEmpty {
            isDeliveredArchiveExpanded = true
        }
        if let first = selectedItem {
            selectedItemId = first.id
            let wps = store.resolveRouteWaypoints(for: first.id, supplyChainMode: isSupplyChainMode)
            selectedWaypointIndex = defaultWaypointIndex(in: wps)
            triggerCameraFocus(.routeOverview)
        }
    }

    private func ensureValidSelectionAfterVaultMutation() {
        if activeDispatchItems.isEmpty && !isSupplyChainMode {
            isDeliveredArchiveExpanded = true
        }
        guard let currentId = selectedItemId,
              store.displayedItemsSource.contains(where: { $0.id == currentId }) else {
            if let fallback = selectedItem {
                selectItemAndFrameRoute(fallback)
            }
            return
        }
    }

    private func selectItemAndFrameRoute(_ item: ItemRecord) {
        withAnimation(.easeInOut(duration: 0.22)) {
            selectedItemId = item.id
            let wps = store.resolveRouteWaypoints(for: item.id, supplyChainMode: isSupplyChainMode)
            selectedWaypointIndex = defaultWaypointIndex(in: wps)
        }
        AtelierHaptics.drawerTransition()
        triggerCameraFocus(.routeOverview)
    }

    private func selectWaypointAndOrbit(index: Int) {
        withAnimation(.easeInOut(duration: 0.20)) {
            selectedWaypointIndex = index
        }
        triggerCameraFocus(.singleWaypoint(index))
    }

    private func triggerCameraFocus(_ kind: GlobeCameraFocusKind) {
        cameraFocusRequest = GlobeCameraFocusRequest(
            kind: kind,
            token: cameraFocusRequest.token + 1
        )
    }

    private func stepperHubLabel(for waypoint: ShipmentWaypoint, index: Int, total: Int) -> String {
        if let rawCode = waypoint.hubCode?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawCode.isEmpty {
            let upper = rawCode.uppercased()
            if upper == "DEST" {
                return "VAULT"
            }
            return upper
        }
        if index == 0 { return isSupplyChainMode ? "MILL" : "ORIGIN" }
        if index == total - 1 { return "VAULT" }
        return "HUB \(index)"
    }

    // MARK: - Floating Left Architectural Stack (330pt)

    private var floatingLeftArchitecturalStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Architectural Header & "+ Log Dispatch"
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SPATIAL JOURNEYS")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.6)
                            .foregroundStyle(palette.accentGold)

                        Text(isSupplyChainMode ? "Mill → Maker Provenance" : "Dispatches & Commissions")
                            .font(AtelierTypography.cardTitle)
                            .foregroundStyle(palette.inkPrimary)
                    }

                    Spacer(minLength: 6)

                    Button {
                        store.activeEditorMode = .create(presetStatus: .inTransit)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("Log Dispatch")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.accentGold)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(palette.accentGold.opacity(palette.isDark ? 0.16 : 0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(palette.accentGold.opacity(0.45), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // 2-Stop Architectural Mode Switcher: Dispatches vs Mill -> Maker Origins
                HStack(spacing: 3) {
                    ForEach(SpatialJourneysMode.allCases) { mode in
                        let isActive = (journeysMode == mode)
                        Button {
                            guard journeysMode != mode else { return }
                            withAnimation(.easeInOut(duration: 0.22)) {
                                journeysMode = mode
                                if mode == .dispatches,
                                   let current = selectedItem,
                                   current.status != .inTransit && current.status != .commissioned {
                                    if let firstActive = activeDispatchItems.first {
                                        selectedItemId = firstActive.id
                                    } else {
                                        isDeliveredArchiveExpanded = true
                                    }
                                }
                                if let item = selectedItem {
                                    selectedItemId = item.id
                                    let wps = store.resolveRouteWaypoints(
                                        for: item.id,
                                        supplyChainMode: mode == .supplyChainOrigins
                                    )
                                    selectedWaypointIndex = defaultWaypointIndex(in: wps)
                                }
                            }
                            AtelierHaptics.drawerTransition()
                            triggerCameraFocus(.routeOverview)
                        } label: {
                            HStack(spacing: 5) {
                                Text(mode.rawValue)
                                    .font(isActive ? AtelierTypography.captionMedium : AtelierTypography.caption)
                                    .lineLimit(1)

                                Text(mode == .dispatches ? "\(activeDispatchItems.count)" : "\(store.displayedItemsSource.count)")
                                    .font(AtelierTypography.folioIndex)
                                    .foregroundStyle(isActive ? palette.accentGold : palette.inkTertiary)
                            }
                            .foregroundStyle(isActive ? palette.inkPrimary : palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(isActive ? palette.surfaceElevated : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isActive ? palette.accentGold.opacity(0.50) : Color.clear,
                                        lineWidth: 0.75
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(palette.surfaceInset.opacity(palette.isDark ? 0.75 : 0.85))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                )

                // Destination Vault Micro-Callout or Supply-Chain Quick Filter
                if isSupplyChainMode {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkTertiary)
                        TextField("Filter piece, house, mill or city…", text: $originsFilterQuery)
                            .textFieldStyle(.plain)
                            .font(AtelierTypography.caption)
                            .foregroundStyle(palette.inkPrimary)
                        if !originsFilterQuery.isEmpty {
                            Button {
                                originsFilterQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(palette.inkTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset.opacity(palette.isDark ? 0.72 : 0.82))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                    )
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.accentGold)
                        Text("VAULT DESTINATION · \(store.destinationCityLabel.uppercased())")
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(0.9)
                            .foregroundStyle(palette.inkSecondary)
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .padding(14)

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            // Scrollable Garment / Dispatch List
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    if isSupplyChainMode {
                        supplyChainRowsSection
                    } else {
                        dispatchesRowsSection
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 490)
        }
        .atelierFloatingGlassPlinth(cornerRadius: 4)
    }

    @ViewBuilder
    private var dispatchesRowsSection: some View {
        let active = activeDispatchItems
        let delivered = deliveredArchiveItems

        if active.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("NO ACTIVE IN-TRANSIT PARCELS")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.inkTertiary)

                Text("All catalogued commissions and incoming parcels have arrived in your closet. Log a new bespoke commission or incoming parcel, or inspect past routes below.")
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(palette.surfaceInset.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(palette.borderHairline, lineWidth: 0.75)
            )
        } else {
            HStack {
                Text("ACTIVE DISPATCHES (\(active.count))")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
                Text("\(store.inTransitItemsCount) TRANSIT · \(store.commissionedItemsCount) MTO")
                    .font(AtelierTypography.folioIndex)
                    .foregroundStyle(palette.inkTertiary)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 2)

            ForEach(active, id: \.id) { item in
                journeyGarmentRow(item: item, allowQuickDeliver: true)
            }
        }

        if !delivered.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        isDeliveredArchiveExpanded.toggle()
                    }
                    AtelierHaptics.drawerTransition()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isDeliveredArchiveExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.accentGold)

                        Text("Delivered Archive")
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)

                        Spacer()

                        Text("\(delivered.count)")
                            .font(AtelierTypography.folioIndex)
                            .foregroundStyle(palette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(palette.surfaceInset)
                            )
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)

                if isDeliveredArchiveExpanded {
                    ForEach(delivered, id: \.id) { item in
                        journeyGarmentRow(item: item, allowQuickDeliver: false)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var supplyChainRowsSection: some View {
        let pieces = supplyChainWardrobeItems
        if pieces.isEmpty {
            Text("No wardrobe pieces match \"\(originsFilterQuery)\".")
                .font(AtelierTypography.caption)
                .foregroundStyle(palette.inkSecondary)
                .padding(10)
        } else {
            HStack {
                Text("MILL → MAKER → WARDROBE (\(pieces.count))")
                    .font(AtelierTypography.architecturalEyebrow)
                    .tracking(1.1)
                    .foregroundStyle(palette.inkSecondary)
                Spacer()
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 2)

            ForEach(pieces, id: \.id) { item in
                journeyGarmentRow(item: item, allowQuickDeliver: item.status == .inTransit || item.status == .commissioned)
            }
        }
    }

    private func journeyGarmentRow(item: ItemRecord, allowQuickDeliver: Bool) -> some View {
        let isSelected = (selectedItem?.id == item.id)
        let landedMinor = item.effectiveLandedMinor ?? item.financials.priceMinor
        let formattedCost = store.formatMoney(landedMinor, currency: item.financials.currency)
        let makerInfo = store.maker(for: item)
        let millInfo = store.mill(for: item)

        let provenanceLine: String = {
            if isSupplyChainMode {
                let millLabel = millInfo?.name ?? item.material.fabricType.displayLabel
                let makerCity = makerInfo?.workshopCity ?? (item.brand.isEmpty ? "Workshop" : item.brand)
                return "\(millLabel) → \(makerCity)"
            } else {
                let carrier = item.shipment.carrier.trimmingCharacters(in: .whitespacesAndNewlines)
                let ref = item.shipment.orderRef.trimmingCharacters(in: .whitespacesAndNewlines)
                if !carrier.isEmpty && !ref.isEmpty {
                    return "\(carrier) · \(ref)"
                } else if !carrier.isEmpty {
                    return carrier
                } else if let city = makerInfo?.workshopCity, !city.isEmpty {
                    return "Origin · \(city)"
                }
                return item.category.displayLabel
            }
        }()

        return VStack(alignment: .leading, spacing: 7) {
            Button {
                selectItemAndFrameRoute(item)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 6) {
                        Circle()
                            .fill(OklchColorEngine.color(from: item.material.oklchPrimary))
                            .frame(width: 7, height: 7)
                            .overlay(
                                Circle()
                                    .strokeBorder(palette.borderStrong, lineWidth: 0.5)
                            )

                        Text((item.brand.isEmpty ? "PRIVATE ATELIER" : item.brand).uppercased())
                            .font(AtelierTypography.architecturalEyebrow)
                            .tracking(1.1)
                            .foregroundStyle(palette.accentGold)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(formattedCost)
                            .font(AtelierTypography.ledgerNumber)
                            .foregroundStyle(palette.inkPrimary)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.name)
                            .font(AtelierTypography.serif(size: 14.5, weight: .medium, relativeTo: .headline))
                            .foregroundStyle(palette.inkPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        GarmentStatusBadge(status: item.status)
                    }

                    Text(provenanceLine)
                        .font(AtelierTypography.caption)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if allowQuickDeliver && (item.status == .inTransit || item.status == .commissioned) {
                HStack(spacing: 8) {
                    if let url = item.resolvedTrackingURL {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: 3) {
                                Text("Track")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8.5, weight: .semibold))
                            }
                            .font(AtelierTypography.captionMedium)
                            .foregroundStyle(palette.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button {
                        store.markItemsDelivered([item.id])
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("Mark Delivered")
                                .font(AtelierTypography.captionMedium)
                        }
                        .foregroundStyle(palette.statusVerdigris)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(palette.statusVerdigris.opacity(palette.isDark ? 0.15 : 0.09))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(palette.statusVerdigris.opacity(0.36), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    isSelected
                        ? palette.accentGold.opacity(palette.isDark ? 0.14 : 0.09)
                        : palette.surfaceElevated.opacity(palette.isDark ? 0.48 : 0.65)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(
                    isSelected ? palette.accentGold.opacity(0.72) : palette.borderHairline,
                    lineWidth: isSelected ? 1.0 : 0.75
                )
        )
    }

    // MARK: - Floating Bottom-Right Waypoint Folio Card (360pt)

    private func floatingBottomRightWaypointFolioCard(
        item: ItemRecord,
        waypoints: [ShipmentWaypoint],
        selectedIdx: Int
    ) -> some View {
        let safeIdx = waypoints.indices.contains(selectedIdx) ? selectedIdx : 0
        let wp = waypoints[safeIdx]
        let hubCodeDisplay = stepperHubLabel(for: wp, index: safeIdx, total: waypoints.count)

        return VStack(alignment: .leading, spacing: 11) {
            // Card Eyebrow & "Frame Route" Reset Button
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\((item.brand.isEmpty ? "ATELIER" : item.brand).uppercased()) · WAYPOINT FOLIO")
                        .font(AtelierTypography.architecturalEyebrow)
                        .tracking(1.3)
                        .foregroundStyle(palette.accentGold)
                        .lineLimit(1)

                    Text(item.name)
                        .font(AtelierTypography.serif(size: 14.5, weight: .medium, relativeTo: .headline))
                        .foregroundStyle(palette.inkPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    AtelierHaptics.drawerTransition()
                    triggerCameraFocus(.routeOverview)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe.europe.africa")
                            .font(.system(size: 10.5, weight: .medium))
                        Text("Arc")
                            .font(AtelierTypography.folioIndex)
                    }
                    .foregroundStyle(palette.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.surfaceInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.borderHairline, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
                .help("Frame Complete Geodesic Arc")
            }

            // Interactive Route Hop Stepper (ORIGIN -> EMA -> CVG -> VAULT or MILL -> MAKER -> VAULT)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(waypoints.enumerated()), id: \.offset) { idx, hop in
                        let isSelectedHop = (idx == safeIdx)
                        let code = stepperHubLabel(for: hop, index: idx, total: waypoints.count)

                        Button {
                            AtelierHaptics.drawerTransition()
                            selectWaypointAndOrbit(index: idx)
                        } label: {
                            HStack(spacing: 4.5) {
                                Circle()
                                    .fill(
                                        hop.isCompleted
                                            ? palette.accentGold
                                            : palette.inkTertiary.opacity(0.45)
                                    )
                                    .frame(width: 5, height: 5)

                                Text(code)
                                    .font(AtelierTypography.folioIndex)
                                    .tracking(0.6)
                                    .foregroundStyle(isSelectedHop ? palette.inkPrimary : palette.inkSecondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(
                                        isSelectedHop
                                            ? palette.accentGold.opacity(palette.isDark ? 0.22 : 0.14)
                                            : palette.surfaceInset.opacity(palette.isDark ? 0.65 : 0.80)
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(
                                        isSelectedHop ? palette.accentGold.opacity(0.75) : palette.borderHairline,
                                        lineWidth: isSelectedHop ? 1.0 : 0.75
                                    )
                            )
                        }
                        .buttonStyle(.plain)

                        if idx < waypoints.count - 1 {
                            Text("→")
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold.opacity(0.75))
                        }
                    }
                }
            }

            Rectangle()
                .fill(palette.goldHairline)
                .frame(height: 0.75)

            // Selected Hub Metadata: City, Country, Hub Code, Tabular Lat/Lon, Customs Badge & Status Note
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(hubCodeDisplay)
                                .font(AtelierTypography.folioIndex)
                                .foregroundStyle(palette.accentGold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(palette.accentGold.opacity(palette.isDark ? 0.18 : 0.11))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .strokeBorder(palette.accentGold.opacity(0.45), lineWidth: 0.75)
                                )

                            Text(wp.countryCode.uppercased())
                                .font(AtelierTypography.architecturalEyebrow)
                                .tracking(1.1)
                                .foregroundStyle(palette.inkSecondary)

                            if !wp.timestampLabel.isEmpty {
                                Text("· \(wp.timestampLabel.uppercased())")
                                    .font(AtelierTypography.architecturalEyebrow)
                                    .tracking(0.8)
                                    .foregroundStyle(palette.inkTertiary)
                                    .lineLimit(1)
                            }
                        }

                        Text(wp.city)
                            .font(AtelierTypography.cardTitle)
                            .foregroundStyle(palette.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    customsClearanceBadge(for: wp)
                }

                // Tabular Monospace Coordinates
                HStack(spacing: 6) {
                    Image(systemName: "location.north.line")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.accentGold)
                    Text(AtelierGlobeMath.formattedCoordinates(wp.coord))
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                }

                // Waypoint Status Note
                Text(wp.statusNote)
                    .font(AtelierTypography.caption)
                    .foregroundStyle(palette.inkPrimary.opacity(0.90))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle()
                .fill(palette.borderHairline)
                .frame(height: 0.75)

            // Footer: Carrier Tracking Link + Discreet Valuation + "Open Dossier ->"
            HStack(alignment: .center, spacing: 10) {
                if let trackingURL = item.resolvedTrackingURL {
                    Button {
                        NSWorkspace.shared.open(trackingURL)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10.5, weight: .medium))
                            Text(
                                item.shipment.carrier.isEmpty
                                    ? "Track Parcel"
                                    : "Track \(item.shipment.carrier)"
                            )
                            .font(AtelierTypography.captionMedium)
                            .lineLimit(1)
                        }
                        .foregroundStyle(palette.accentGold)
                    }
                    .buttonStyle(.plain)
                } else if !item.shipment.tracking.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(item.shipment.tracking)
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                } else {
                    Text("LANDED \(store.formatMoney(item.effectiveLandedMinor ?? item.financials.priceMinor, currency: item.financials.currency))")
                        .font(AtelierTypography.folioIndex)
                        .foregroundStyle(palette.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Button {
                    store.openInspectionDrawer(for: item.id)
                } label: {
                    HStack(spacing: 4) {
                        Text("Open Dossier →")
                            .font(AtelierTypography.captionMedium)
                            .tracking(0.2)
                    }
                    .foregroundStyle(palette.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(palette.accentGold.opacity(palette.isDark ? 0.22 : 0.14))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(palette.accentGold.opacity(0.62), lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .atelierFloatingGlassPlinth(cornerRadius: 4, isHighlighted: true)
        .overlay(AtelierGoldRegistrationCorners())
    }

    private func customsClearanceBadge(for wp: ShipmentWaypoint) -> some View {
        let isCleared = wp.customsCleared
        let tint = isCleared ? palette.statusVerdigris : palette.accentGold
        let label = isCleared ? "CUSTOMS CLEARED" : "PENDING CLEARANCE"

        return HStack(spacing: 4) {
            Image(systemName: isCleared ? "checkmark.seal.fill" : "clock")
                .font(.system(size: 9, weight: .semibold))
            Text(label)
                .font(AtelierTypography.architecturalEyebrow)
                .tracking(0.8)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(tint.opacity(palette.isDark ? 0.15 : 0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .strokeBorder(tint.opacity(0.36), lineWidth: 0.75)
        )
    }
}
