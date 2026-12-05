import Foundation

/// Input candidate passed from PhotoKit or Shortcuts into `ScreenshotAnalyzer`.
public struct ScreenshotCandidate: Sendable {
    public let id: String
    public let data: Data

    public init(id: String, data: Data) {
        self.id = id
        self.data = data
    }
}

/// Result of analyzing a batch of recent screenshots to automatically locate
/// a Calibration Marker screenshot and/or a Clean Home Screen wallpaper screenshot.
public struct ScreenshotScanResult: Sendable {
    public let calibrationID: String?
    public let calibrationData: Data?
    public let calibrationResult: CalibrationResult?

    public let cleanWallpaperID: String?
    public let cleanWallpaperData: Data?
    public let cleanWallpaperConfidence: Double?

    public let scannedCount: Int

    public init(
        calibrationID: String?,
        calibrationData: Data?,
        calibrationResult: CalibrationResult?,
        cleanWallpaperID: String?,
        cleanWallpaperData: Data?,
        cleanWallpaperConfidence: Double?,
        scannedCount: Int
    ) {
        self.calibrationID = calibrationID
        self.calibrationData = calibrationData
        self.calibrationResult = calibrationResult
        self.cleanWallpaperID = cleanWallpaperID
        self.cleanWallpaperData = cleanWallpaperData
        self.cleanWallpaperConfidence = cleanWallpaperConfidence
        self.scannedCount = scannedCount
    }
}

/// Automatically identifies Calibration Marker screenshots and matching Blank Home Screen wallpaper
/// screenshots from recent screen-sized captures.
public enum ScreenshotAnalyzer {
    /// Analyzes candidates ordered newest-first.
    ///
    /// - Parameters:
    ///   - candidates: Recent screenshot assets ordered newest-first.
    ///   - expectedSize: Optional physical screen pixel dimensions `(width, height)` to filter out unrelated/cropped images.
    ///   - existingCleanWallpaper: Previously saved clean wallpaper buffer used to refine calibration if no new wallpaper was captured.
    public static func analyze(
        candidates: [ScreenshotCandidate],
        expectedSize: (width: Int, height: Int)? = nil,
        existingCleanWallpaper: ImageBuffer? = nil
    ) -> ScreenshotScanResult {
        var decoded: [(id: String, data: Data, buffer: ImageBuffer)] = []
        decoded.reserveCapacity(min(candidates.count, 10))

        for candidate in candidates {
            guard let dims = try? WallpaperCropper.imageDimensions(from: candidate.data) else { continue }
            if let expectedSize {
                let matchesExact = (dims.width == expectedSize.width && dims.height == expectedSize.height)
                guard matchesExact else { continue }
            } else {
                // Only consider portrait phone-aspect captures.
                guard dims.height > dims.width, dims.width >= 320 else { continue }
            }
            if let buf = try? ImageBuffer(data: candidate.data) {
                decoded.append((candidate.id, candidate.data, buf))
            }
            if decoded.count >= 8 { break }
        }

        // 1. Find the newest screenshot containing the 4-Quadrant Calibration Marker.
        var calibIndex: Int?
        var initialCalibResult: CalibrationResult?
        for (idx, item) in decoded.enumerated() {
            if let result = try? CalibrationDetector.detect(in: item.buffer) {
                calibIndex = idx
                initialCalibResult = result
                break
            }
        }

        // 2. Score remaining screenshots as Clean Blank Home Screen Wallpaper candidates.
        var bestCleanIndex: Int?
        var bestCleanScore = 0.0

        let referenceRegion: PixelRect? = initialCalibResult?.rect
        let calibBuffer = calibIndex.map { decoded[$0].buffer }

        for (idx, item) in decoded.enumerated() {
            if idx == calibIndex { continue }
            // Skip any older calibration screenshots so we never accidentally treat one as clean wallpaper.
            if (try? CalibrationDetector.detect(in: item.buffer)) != nil { continue }

            let smoothness = interiorWallpaperCleanlinessScore(
                in: item.buffer,
                focusRect: referenceRegion
            )

            let combinedScore: Double
            if let calibBuffer, let calibRect = referenceRegion {
                // Must share the same wallpaper along outer margins around the widget slot.
                let marginSimilarity = outerMarginSimilarity(
                    candidate: item.buffer,
                    calibration: calibBuffer,
                    widgetRect: calibRect
                )
                guard marginSimilarity >= 0.65 else { continue }
                combinedScore = marginSimilarity * 0.70 + smoothness * 0.30
            } else {
                // Without a calibration shot to compare margins against, require high visual cleanliness
                // in the widget zones to avoid grabbing text-heavy app screenshots (Safari, Settings, Messages).
                guard smoothness >= 0.80 else { continue }
                combinedScore = smoothness
            }

            if combinedScore > bestCleanScore {
                bestCleanScore = combinedScore
                bestCleanIndex = idx
            }
        }

        // 3. Re-run CalibrationDetector with diff support if we have a paired clean wallpaper.
        var finalCalibResult = initialCalibResult
        if let calibBuffer {
            let diffCleanBuffer: ImageBuffer? = if let bestCleanIndex {
                decoded[bestCleanIndex].buffer
            } else {
                existingCleanWallpaper
            }
            if let refined = try? CalibrationDetector.detect(in: calibBuffer, cleanWallpaper: diffCleanBuffer) {
                finalCalibResult = refined
            }
        }

        return ScreenshotScanResult(
            calibrationID: calibIndex.map { decoded[$0].id },
            calibrationData: calibIndex.map { decoded[$0].data },
            calibrationResult: finalCalibResult,
            cleanWallpaperID: bestCleanIndex.map { decoded[$0].id },
            cleanWallpaperData: bestCleanIndex.map { decoded[$0].data },
            cleanWallpaperConfidence: bestCleanIndex != nil ? bestCleanScore : nil,
            scannedCount: decoded.count
        )
    }

    // MARK: - Scoring Helpers

    /// Measures how similar two screenshots are in the wallpaper margins outside the widget rectangle and below the status bar.
    private static func outerMarginSimilarity(
        candidate: ImageBuffer,
        calibration: ImageBuffer,
        widgetRect: PixelRect
    ) -> Double {
        guard candidate.width == calibration.width,
              candidate.height == calibration.height else {
            return 0
        }
        let w = candidate.width
        let h = candidate.height
        let minY = max(Int(Double(h) * 0.06), widgetRect.y - Int(Double(widgetRect.height) * 0.25))
        let maxY = min(Int(Double(h) * 0.82), widgetRect.maxY + Int(Double(widgetRect.height) * 0.25))

        var matched = 0
        var total = 0

        let leftBandMaxX = max(4, widgetRect.x - 6)
        let rightBandMinX = min(w - 4, widgetRect.maxX + 6)
        let stepY = max(4, (maxY - minY) / 30)

        var y = minY
        while y < maxY {
            // Sample outer-left and outer-right margins (where icons do not cover wallpaper).
            for x in stride(from: 6, to: leftBandMaxX, by: max(4, leftBandMaxX / 6)) {
                total += 1
                if pixelDistance(candidate, calibration, x: x, y: y) < 0.08 {
                    matched += 1
                }
            }
            for x in stride(from: rightBandMinX, to: w - 6, by: max(4, (w - 6 - rightBandMinX) / 6)) {
                total += 1
                if pixelDistance(candidate, calibration, x: x, y: y) < 0.08 {
                    matched += 1
                }
            }
            // Directly above widget (still below status bar) if room exists.
            if y < widgetRect.y - 6 || y > widgetRect.maxY + 6 {
                for frac in [0.25, 0.5, 0.75] {
                    let x = Int(Double(w) * frac)
                    total += 1
                    if pixelDistance(candidate, calibration, x: x, y: y) < 0.08 {
                        matched += 1
                    }
                }
            }
            y += stepY
        }

        return total > 0 ? Double(matched) / Double(total) : 0
    }

    /// Estimates how free of sharp UI/text/icon rectangles the target widget area is (1.0 = smooth wallpaper).
    private static func interiorWallpaperCleanlinessScore(
        in image: ImageBuffer,
        focusRect: PixelRect?
    ) -> Double {
        let w = image.width
        let h = image.height
        let rect = focusRect ?? PixelRect(
            x: Int(Double(w) * 0.08),
            y: Int(Double(h) * 0.10),
            width: Int(Double(w) * 0.84),
            height: Int(Double(h) * 0.58)
        )

        var sharpEdges = 0
        var samples = 0
        let stepX = max(6, rect.width / 40)
        let stepY = max(6, rect.height / 30)

        var y = rect.y + 4
        while y < rect.maxY - 4 {
            var x = rect.x + 4
            while x < rect.maxX - 8 {
                let c1 = image.rgb(x: x, y: y)
                let c2 = image.rgb(x: x + 4, y: y)
                let jump = max(abs(c1.r - c2.r), max(abs(c1.g - c2.g), abs(c1.b - c2.b)))
                if jump > 0.22 {
                    sharpEdges += 1
                }
                samples += 1
                x += stepX
            }
            y += stepY
        }

        guard samples > 0 else { return 0 }
        let edgeRatio = Double(sharpEdges) / Double(samples)
        return max(0.0, min(1.0, 1.0 - edgeRatio * 2.5))
    }

    private static func pixelDistance(_ a: ImageBuffer, _ b: ImageBuffer, x: Int, y: Int) -> Double {
        let ca = a.rgb(x: x, y: y)
        let cb = b.rgb(x: x, y: y)
        return max(abs(ca.r - cb.r), max(abs(ca.g - cb.g), abs(ca.b - cb.b)))
    }
}
