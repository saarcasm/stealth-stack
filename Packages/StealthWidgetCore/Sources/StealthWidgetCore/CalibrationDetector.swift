import Foundation

public enum CalibrationDetectionError: Error, LocalizedError, Equatable, Sendable {
    case markerNotFound
    case lowConfidence(Double)
    case unexpectedGeometry(PixelRect)

    public var errorDescription: String? {
        switch self {
        case .markerNotFound:
            return "Could not locate the 4-quadrant Calibration Marker widget in this screenshot. Make sure the widget is set to Calibration Marker mode and fully visible."
        case .lowConfidence(let score):
            let percent = Int((score * 100).rounded())
            return "Calibration match confidence was too low (\(percent)%). Please use Default Home Screen style (not Tinted) when calibrating."
        case .unexpectedGeometry(let rect):
            return "Detected area (\(rect.width)×\(rect.height)) does not match a Medium (4×2) widget."
        }
    }
}

/// Automatically locates the exact pixel bounding box of the 4-Quadrant Calibration Marker widget
/// in an iPhone Home Screen screenshot, regardless of iPhone model, Display Zoom, or iOS icon size.
public enum CalibrationDetector {
    private enum Quadrant: UInt8 {
        case none = 0
        case topLeftMagenta = 1
        case topRightCyan = 2
        case bottomLeftYellow = 3
        case bottomRightGreen = 4
    }

    /// Detects the exact pixel rectangle `(x, y, width, height)` covered by the calibration widget.
    ///
    /// - Parameters:
    ///   - calibrationImage: Screenshot containing the widget in Calibration Marker mode.
    ///   - cleanWallpaper: Optional empty Home Screen wallpaper screenshot of matching dimensions, used to
    ///     disambiguate edge pixels if the wallpaper shares colors near the widget boundary.
    public static func detect(
        in calibrationImage: ImageBuffer,
        cleanWallpaper: ImageBuffer? = nil
    ) throws -> CalibrationResult {
        let w = calibrationImage.width
        let h = calibrationImage.height
        guard w >= 200, h >= 400 else {
            throw ImageProcessingError.unsupportedDimensions
        }

        let matchingBackground: ImageBuffer? = if let cleanWallpaper,
            cleanWallpaper.width == w,
            cleanWallpaper.height == h {
            cleanWallpaper
        } else {
            nil
        }

        let stride = max(2, min(w, h) / 300)
        let gridW = w / stride
        let gridH = h / stride
        let minGridY = max(0, Int(Double(gridH) * 0.02))
        let maxGridY = min(gridH, Int(Double(gridH) * 0.92))

        var topRuns: [(startGY: Int, endGY: Int, minGX: Int, maxGX: Int, score: Int)] = []
        var botRuns: [(startGY: Int, endGY: Int, minGX: Int, maxGX: Int, score: Int)] = []

        let minPerRow = max(6, Int(Double(gridW) * 0.14))

        var curTopStart: Int?
        var curTopMinGX = Int.max
        var curTopMaxGX = 0
        var curTopScore = 0

        var curBotStart: Int?
        var curBotMinGX = Int.max
        var curBotMaxGX = 0
        var curBotScore = 0

        var rowEntries: [(gy: Int, minMagGX: Int, maxMagGX: Int, minCynGX: Int, maxCynGX: Int, minYelGX: Int, maxYelGX: Int, minGrnGX: Int, maxGrnGX: Int, magCount: Int, cynCount: Int, yelCount: Int, grnCount: Int)] = []
        rowEntries.reserveCapacity(maxGridY - minGridY)

        for gy in minGridY..<maxGridY {
            let y = gy * stride
            var magCount = 0
            var cynCount = 0
            var yelCount = 0
            var grnCount = 0

            var minMagGX = Int.max
            var maxMagGX = -1
            var minCynGX = Int.max
            var maxCynGX = -1
            var minYelGX = Int.max
            var maxYelGX = -1
            var minGrnGX = Int.max
            var maxGrnGX = -1

            for gx in 0..<gridW {
                let x = gx * stride
                let q = classifyPixel(in: calibrationImage, background: matchingBackground, x: x, y: y)
                switch q {
                case .topLeftMagenta:
                    magCount += 1
                    minMagGX = min(minMagGX, gx)
                    maxMagGX = max(maxMagGX, gx)
                case .topRightCyan:
                    cynCount += 1
                    minCynGX = min(minCynGX, gx)
                    maxCynGX = max(maxCynGX, gx)
                case .bottomLeftYellow:
                    yelCount += 1
                    minYelGX = min(minYelGX, gx)
                    maxYelGX = max(maxYelGX, gx)
                case .bottomRightGreen:
                    grnCount += 1
                    minGrnGX = min(minGrnGX, gx)
                    maxGrnGX = max(maxGrnGX, gx)
                case .none:
                    break
                }
            }

            rowEntries.append((gy, minMagGX, maxMagGX, minCynGX, maxCynGX, minYelGX, maxYelGX, minGrnGX, maxGrnGX, magCount, cynCount, yelCount, grnCount))

            let isTopRow = magCount >= minPerRow && cynCount >= minPerRow && minMagGX < maxCynGX
            if isTopRow {
                if curTopStart == nil {
                    curTopStart = gy
                    curTopMinGX = minMagGX
                    curTopMaxGX = maxCynGX
                    curTopScore = magCount + cynCount
                } else {
                    curTopMinGX = min(curTopMinGX, minMagGX)
                    curTopMaxGX = max(curTopMaxGX, maxCynGX)
                    curTopScore += magCount + cynCount
                }
            } else if let start = curTopStart {
                if gy - start >= 4 {
                    topRuns.append((start, gy - 1, curTopMinGX, curTopMaxGX, curTopScore))
                }
                curTopStart = nil
            }

            let isBotRow = yelCount >= minPerRow && grnCount >= minPerRow && minYelGX < maxGrnGX
            if isBotRow {
                if curBotStart == nil {
                    curBotStart = gy
                    curBotMinGX = minYelGX
                    curBotMaxGX = maxGrnGX
                    curBotScore = yelCount + grnCount
                } else {
                    curBotMinGX = min(curBotMinGX, minYelGX)
                    curBotMaxGX = max(curBotMaxGX, maxGrnGX)
                    curBotScore += yelCount + grnCount
                }
            } else if let start = curBotStart {
                if gy - start >= 4 {
                    botRuns.append((start, gy - 1, curBotMinGX, curBotMaxGX, curBotScore))
                }
                curBotStart = nil
            }
        }

        if let start = curTopStart, maxGridY - start >= 4 {
            topRuns.append((start, maxGridY - 1, curTopMinGX, curTopMaxGX, curTopScore))
        }
        if let start = curBotStart, maxGridY - start >= 4 {
            botRuns.append((start, maxGridY - 1, curBotMinGX, curBotMaxGX, curBotScore))
        }

        // Pair a top (Magenta/Cyan) run directly above a bottom (Yellow/Green) run with horizontal alignment.
        var bestPair: (
            top: (startGY: Int, endGY: Int, minGX: Int, maxGX: Int, score: Int),
            bot: (startGY: Int, endGY: Int, minGX: Int, maxGX: Int, score: Int),
            combinedScore: Int
        )?

        let maxAllowedGapGY = max(3, Int(Double(gridH) * 0.03))
        let maxAlignDiffGX = max(4, Int(Double(gridW) * 0.12))

        for top in topRuns {
            for bot in botRuns {
                let gap = bot.startGY - top.endGY
                guard gap >= -2, gap <= maxAllowedGapGY else { continue }
                guard abs(top.minGX - bot.minGX) <= maxAlignDiffGX,
                      abs(top.maxGX - bot.maxGX) <= maxAlignDiffGX else {
                    continue
                }
                let combined = top.score + bot.score
                if bestPair == nil || combined > bestPair!.combinedScore {
                    bestPair = (top, bot, combined)
                }
            }
        }

        guard let pair = bestPair else {
            throw CalibrationDetectionError.markerNotFound
        }

        // Use median bounds across the middle rows of the detected runs so a single noisy row cannot skew coarse bounds.
        let topMidRows = rowEntries.filter { $0.gy >= pair.top.startGY + 1 && $0.gy <= pair.top.endGY - 1 }
        let botMidRows = rowEntries.filter { $0.gy >= pair.bot.startGY + 1 && $0.gy <= pair.bot.endGY - 1 }
        let coarseMinCandidates = (topMidRows.map(\.minMagGX) + botMidRows.map(\.minYelGX)).filter { $0 >= 0 && $0 < gridW }
        let coarseMaxCandidates = (topMidRows.map(\.maxCynGX) + botMidRows.map(\.maxGrnGX)).filter { $0 >= 0 && $0 < gridW }
        let coarseMinGX = median(coarseMinCandidates) ?? min(pair.top.minGX, pair.bot.minGX)
        let coarseMaxGX = median(coarseMaxCandidates) ?? max(pair.top.maxGX, pair.bot.maxGX)

        let coarseMinX = max(0, coarseMinGX * stride)
        let coarseMaxX = min(w - 1, (coarseMaxGX + 1) * stride)
        let coarseMinY = max(0, pair.top.startGY * stride)
        let coarseMaxY = min(h - 1, (pair.bot.endGY + 1) * stride)
        let coarseMidY = ((pair.top.endGY + pair.bot.startGY) / 2) * stride

        let estW = max(1, coarseMaxX - coarseMinX + 1)
        let estH = max(1, coarseMaxY - coarseMinY + 1)

        // Refine horizontal edges (minX, maxX) across vertical bands away from rounded corners & center split.
        let refinedEdgesX = refineHorizontalEdges(
            in: calibrationImage,
            background: matchingBackground,
            coarseMinX: coarseMinX,
            coarseMaxX: coarseMaxX,
            coarseMinY: coarseMinY,
            coarseMidY: coarseMidY,
            coarseMaxY: coarseMaxY,
            estW: estW,
            estH: estH
        )

        let minX = refinedEdgesX.minX
        let maxX = refinedEdgesX.maxX
        let refinedW = maxX - minX + 1

        // Refine vertical edges (minY, maxY) across outer-safe horizontal bands away from corners & center badge.
        let refinedEdgesY = refineVerticalEdges(
            in: calibrationImage,
            background: matchingBackground,
            minX: minX,
            maxX: maxX,
            refinedW: refinedW,
            coarseMinY: coarseMinY,
            coarseMaxY: coarseMaxY,
            estH: estH
        )

        let minY = refinedEdgesY.minY
        let maxY = refinedEdgesY.maxY

        let finalRect = PixelRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        ).clamped(toWidth: w, height: h)

        let aspect = Double(finalRect.width) / Double(max(1, finalRect.height))
        guard finalRect.width >= Int(Double(w) * 0.55),
              aspect >= 1.35,
              aspect <= 2.85 else {
            throw CalibrationDetectionError.unexpectedGeometry(finalRect)
        }

        let confidence = computeQuadrantConfidence(
            in: calibrationImage,
            background: matchingBackground,
            rect: finalRect
        )
        guard confidence >= 0.80 else {
            throw CalibrationDetectionError.lowConfidence(confidence)
        }

        let cornerRadius = estimateCornerRadius(
            in: calibrationImage,
            background: matchingBackground,
            rect: finalRect
        )

        return CalibrationResult(
            rect: finalRect,
            confidence: confidence,
            estimatedCornerRadius: cornerRadius,
            usedBackgroundDiff: matchingBackground != nil
        )
    }

    // MARK: - Edge Refinement

    private static func refineHorizontalEdges(
        in image: ImageBuffer,
        background: ImageBuffer?,
        coarseMinX: Int,
        coarseMaxX: Int,
        coarseMinY: Int,
        coarseMidY: Int,
        coarseMaxY: Int,
        estW: Int,
        estH: Int
    ) -> (minX: Int, maxX: Int) {
        let insetY = max(8, Int(Double(estH) * 0.18))
        let midPadY = max(4, Int(Double(estH) * 0.05))
        let innerSearchInset = max(24, estW / 8)

        let upperStartY = min(coarseMidY - midPadY, coarseMinY + insetY)
        let upperEndY = max(upperStartY, coarseMidY - midPadY)
        let lowerStartY = min(coarseMaxY - insetY, coarseMidY + midPadY)
        let lowerEndY = max(lowerStartY, coarseMaxY - insetY)

        var leftCandidates: [Int] = []
        var rightCandidates: [Int] = []

        func scanRows(_ range: ClosedRange<Int>, leftQuad: Quadrant, rightQuad: Quadrant) {
            let rowStep = max(1, (range.upperBound - range.lowerBound) / 35)
            var y = range.lowerBound
            while y <= range.upperBound {
                let startLeftX = min(image.width - 1, coarseMinX + innerSearchInset)
                if let lx = walkOutwardLeft(
                    in: image,
                    background: background,
                    y: y,
                    startX: startLeftX,
                    minLimitX: max(0, coarseMinX - 40),
                    expected: leftQuad
                ) {
                    leftCandidates.append(lx)
                }

                let startRightX = max(0, coarseMaxX - innerSearchInset)
                if let rx = walkOutwardRight(
                    in: image,
                    background: background,
                    y: y,
                    startX: startRightX,
                    maxLimitX: min(image.width - 1, coarseMaxX + 40),
                    expected: rightQuad
                ) {
                    rightCandidates.append(rx)
                }

                y += rowStep
            }
        }

        if upperStartY <= upperEndY {
            scanRows(upperStartY...upperEndY, leftQuad: .topLeftMagenta, rightQuad: .topRightCyan)
        }
        if lowerStartY <= lowerEndY {
            scanRows(lowerStartY...lowerEndY, leftQuad: .bottomLeftYellow, rightQuad: .bottomRightGreen)
        }

        let minX = median(leftCandidates) ?? coarseMinX
        let maxX = median(rightCandidates) ?? coarseMaxX
        return (minX, max(minX + 1, maxX))
    }

    private static func refineVerticalEdges(
        in image: ImageBuffer,
        background: ImageBuffer?,
        minX: Int,
        maxX: Int,
        refinedW: Int,
        coarseMinY: Int,
        coarseMaxY: Int,
        estH: Int
    ) -> (minY: Int, maxY: Int) {
        let innerSearchInsetY = max(24, estH / 6)

        let leftBand = (minX + Int(Double(refinedW) * 0.16))...(minX + Int(Double(refinedW) * 0.24))
        let rightBand = (maxX - Int(Double(refinedW) * 0.24))...(maxX - Int(Double(refinedW) * 0.16))

        var topCandidates: [Int] = []
        var botCandidates: [Int] = []

        func scanCols(_ range: ClosedRange<Int>, topQuad: Quadrant, botQuad: Quadrant) {
            guard range.lowerBound <= range.upperBound else { return }
            let colStep = max(1, (range.upperBound - range.lowerBound) / 20)
            var x = range.lowerBound
            while x <= range.upperBound {
                let startTopY = min(image.height - 1, coarseMinY + innerSearchInsetY)
                if let ty = walkOutwardUp(
                    in: image,
                    background: background,
                    x: x,
                    startY: startTopY,
                    minLimitY: max(0, coarseMinY - 40),
                    expected: topQuad
                ) {
                    topCandidates.append(ty)
                }

                let startBotY = max(0, coarseMaxY - innerSearchInsetY)
                if let by = walkOutwardDown(
                    in: image,
                    background: background,
                    x: x,
                    startY: startBotY,
                    maxLimitY: min(image.height - 1, coarseMaxY + 40),
                    expected: botQuad
                ) {
                    botCandidates.append(by)
                }
                x += colStep
            }
        }

        scanCols(leftBand, topQuad: .topLeftMagenta, botQuad: .bottomLeftYellow)
        scanCols(rightBand, topQuad: .topRightCyan, botQuad: .bottomRightGreen)

        let minY = median(topCandidates) ?? coarseMinY
        let maxY = median(botCandidates) ?? coarseMaxY
        return (minY, max(minY + 1, maxY))
    }

    // MARK: - Outward Boundary Walkers

    private static func walkOutwardLeft(
        in image: ImageBuffer,
        background: ImageBuffer?,
        y: Int,
        startX: Int,
        minLimitX: Int,
        expected: Quadrant
    ) -> Int? {
        var interiorStart = startX
        // Ensure we actually begin inside the quadrant (handles slight center occlusion or noise).
        while interiorStart > minLimitX && !isWidgetQuadrantPixel(image, background: background, x: interiorStart, y: y, expected: expected) {
            interiorStart -= 1
        }
        guard isWidgetQuadrantPixel(image, background: background, x: interiorStart, y: y, expected: expected) else {
            return nil
        }

        var lastMatch = interiorStart
        var consecutiveMisses = 0
        var x = interiorStart
        while x >= minLimitX {
            if isWidgetQuadrantPixel(image, background: background, x: x, y: y, expected: expected) {
                lastMatch = x
                consecutiveMisses = 0
            } else {
                consecutiveMisses += 1
                if consecutiveMisses >= 2 { break }
            }
            x -= 1
        }
        return lastMatch
    }

    private static func walkOutwardRight(
        in image: ImageBuffer,
        background: ImageBuffer?,
        y: Int,
        startX: Int,
        maxLimitX: Int,
        expected: Quadrant
    ) -> Int? {
        var interiorStart = startX
        while interiorStart < maxLimitX && !isWidgetQuadrantPixel(image, background: background, x: interiorStart, y: y, expected: expected) {
            interiorStart += 1
        }
        guard isWidgetQuadrantPixel(image, background: background, x: interiorStart, y: y, expected: expected) else {
            return nil
        }

        var lastMatch = interiorStart
        var consecutiveMisses = 0
        var x = interiorStart
        while x <= maxLimitX {
            if isWidgetQuadrantPixel(image, background: background, x: x, y: y, expected: expected) {
                lastMatch = x
                consecutiveMisses = 0
            } else {
                consecutiveMisses += 1
                if consecutiveMisses >= 2 { break }
            }
            x += 1
        }
        return lastMatch
    }

    private static func walkOutwardUp(
        in image: ImageBuffer,
        background: ImageBuffer?,
        x: Int,
        startY: Int,
        minLimitY: Int,
        expected: Quadrant
    ) -> Int? {
        var interiorStart = startY
        while interiorStart > minLimitY && !isWidgetQuadrantPixel(image, background: background, x: x, y: interiorStart, expected: expected) {
            interiorStart -= 1
        }
        guard isWidgetQuadrantPixel(image, background: background, x: x, y: interiorStart, expected: expected) else {
            return nil
        }

        var lastMatch = interiorStart
        var consecutiveMisses = 0
        var y = interiorStart
        while y >= minLimitY {
            if isWidgetQuadrantPixel(image, background: background, x: x, y: y, expected: expected) {
                lastMatch = y
                consecutiveMisses = 0
            } else {
                consecutiveMisses += 1
                if consecutiveMisses >= 2 { break }
            }
            y -= 1
        }
        return lastMatch
    }

    private static func walkOutwardDown(
        in image: ImageBuffer,
        background: ImageBuffer?,
        x: Int,
        startY: Int,
        maxLimitY: Int,
        expected: Quadrant
    ) -> Int? {
        var interiorStart = startY
        while interiorStart < maxLimitY && !isWidgetQuadrantPixel(image, background: background, x: x, y: interiorStart, expected: expected) {
            interiorStart += 1
        }
        guard isWidgetQuadrantPixel(image, background: background, x: x, y: interiorStart, expected: expected) else {
            return nil
        }

        var lastMatch = interiorStart
        var consecutiveMisses = 0
        var y = interiorStart
        while y <= maxLimitY {
            if isWidgetQuadrantPixel(image, background: background, x: x, y: y, expected: expected) {
                lastMatch = y
                consecutiveMisses = 0
            } else {
                consecutiveMisses += 1
                if consecutiveMisses >= 2 { break }
            }
            y += 1
        }
        return lastMatch
    }

    // MARK: - Verification & Corner Estimation

    private static func computeQuadrantConfidence(
        in image: ImageBuffer,
        background: ImageBuffer?,
        rect: PixelRect
    ) -> Double {
        let midX = rect.x + rect.width / 2
        let midY = rect.y + rect.height / 2

        // Sample outer rings of each quadrant (avoiding center instruction pill and corner rounding).
        let bands: [(xFrac: ClosedRange<Double>, yFrac: ClosedRange<Double>, quad: Quadrant)] = [
            (0.08...0.24, 0.16...0.36, .topLeftMagenta),
            (0.76...0.92, 0.16...0.36, .topRightCyan),
            (0.08...0.24, 0.64...0.84, .bottomLeftYellow),
            (0.76...0.92, 0.64...0.84, .bottomRightGreen)
        ]

        var matched = 0
        var total = 0

        for band in bands {
            for ix in 0..<5 {
                let fx = band.xFrac.lowerBound + (band.xFrac.upperBound - band.xFrac.lowerBound) * (Double(ix) / 4.0)
                let x = min(image.width - 1, max(0, rect.x + Int(Double(rect.width) * fx)))
                for iy in 0..<4 {
                    let fy = band.yFrac.lowerBound + (band.yFrac.upperBound - band.yFrac.lowerBound) * (Double(iy) / 3.0)
                    let y = min(image.height - 1, max(0, rect.y + Int(Double(rect.height) * fy)))
                    // Ensure sample respects quadrant side of midpoints.
                    let validSide: Bool = switch band.quad {
                    case .topLeftMagenta: x < midX && y < midY
                    case .topRightCyan: x >= midX && y < midY
                    case .bottomLeftYellow: x < midX && y >= midY
                    case .bottomRightGreen: x >= midX && y >= midY
                    case .none: false
                    }
                    guard validSide else { continue }
                    total += 1
                    if isWidgetQuadrantPixel(image, background: background, x: x, y: y, expected: band.quad) {
                        matched += 1
                    }
                }
            }
        }

        return total > 0 ? Double(matched) / Double(total) : 0.0
    }

    private static func estimateCornerRadius(
        in image: ImageBuffer,
        background: ImageBuffer?,
        rect: PixelRect
    ) -> Double {
        let maxSearch = min(rect.width / 4, rect.height / 3)
        guard maxSearch > 8 else { return 60 }
        let y = rect.y + 1
        for dx in 0..<maxSearch {
            if isWidgetQuadrantPixel(image, background: background, x: rect.x + dx, y: y, expected: .topLeftMagenta) {
                return max(16, Double(dx))
            }
        }
        return Double(rect.height) * 0.13
    }

    // MARK: - Pixel Color Classification

    private static func isWidgetQuadrantPixel(
        _ image: ImageBuffer,
        background: ImageBuffer?,
        x: Int,
        y: Int,
        expected: Quadrant
    ) -> Bool {
        let classified = classifyPixel(in: image, background: background, x: x, y: y)
        return classified == expected
    }

    /// Classifies a pixel as one of the 4 calibration quadrant colors.
    /// `ImageBuffer` normalizes screenshots into sRGB, while pure-primary separation thresholds remain
    /// tolerant of minor Display P3 / compression shifts without falsely matching natural wallpaper hues.
    private static func classifyPixel(
        in image: ImageBuffer,
        background: ImageBuffer?,
        x: Int,
        y: Int
    ) -> Quadrant {
        let c = image.rgb(x: x, y: y)
        let candidate: Quadrant

        if c.r > 0.72 && c.b > 0.72 && (min(c.r, c.b) - c.g) > 0.45 {
            candidate = .topLeftMagenta
        } else if c.g > 0.72 && c.b > 0.72 && (min(c.g, c.b) - c.r) > 0.42 {
            candidate = .topRightCyan
        } else if c.r > 0.72 && c.g > 0.72 && (min(c.r, c.g) - c.b) > 0.45 {
            candidate = .bottomLeftYellow
        } else if c.g > 0.72 && (c.g - c.r) > 0.42 && (c.g - c.b) > 0.45 {
            candidate = .bottomRightGreen
        } else {
            return .none
        }

        // If a clean wallpaper screenshot of identical dimensions is supplied, filter out rare pixels
        // where the wallpaper itself already happened to match this exact quadrant color & intensity.
        if let background {
            let b = background.rgb(x: x, y: y)
            let diff = max(abs(c.r - b.r), max(abs(c.g - b.g), abs(c.b - b.b)))
            if diff < 0.10 {
                return .none
            }
        }

        return candidate
    }

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
