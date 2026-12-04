import CoreGraphics
import Foundation
import Testing
@testable import StealthWidgetCore

@Suite("CalibrationDetector")
struct CalibrationDetectorTests {
    /// Generates a synthetic screenshot with a photographic gradient wallpaper, optional icon noise,
    /// and a 4-Quadrant rounded-rectangle Calibration Widget (with a center pill badge) at `targetRect`.
    private func makeSyntheticScreenshots(
        screenW: Int,
        screenH: Int,
        targetRect: PixelRect,
        cornerRadius: Double = 60,
        useDisplayP3: Bool = false,
        addIconsAndWallpaperNoise: Bool = true
    ) throws -> (clean: ImageBuffer, calibration: ImageBuffer) {
        let colorSpace = (useDisplayP3
            ? CGColorSpace(name: CGColorSpace.displayP3)
            : CGColorSpace(name: CGColorSpace.sRGB)) ?? CGColorSpaceCreateDeviceRGB()

        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        func render(_ drawExtra: (CGContext) -> Void) throws -> ImageBuffer {
            guard let ctx = CGContext(
                data: nil,
                width: screenW,
                height: screenH,
                bitsPerComponent: 8,
                bytesPerRow: screenW * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                throw ImageProcessingError.invalidImageData
            }

            // Paint a rich gradient wallpaper (note: CGContext origin is bottom-left).
            for y in 0..<screenH {
                let fy = Double(y) / Double(screenH)
                let rowR = CGFloat(0.18 + 0.42 * fy)
                let rowG = CGFloat(0.24 + 0.35 * sin(fy * .pi))
                let rowB = CGFloat(0.55 + 0.35 * (1.0 - fy))
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [rowR, rowG, rowB, 1.0])!)
                ctx.fill(CGRect(x: 0, y: y, width: screenW, height: 1))
            }

            if addIconsAndWallpaperNoise {
                // Draw simulated Home Screen icons & dock at bottom (in CGContext bottom-left coords).
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.95, 0.25, 0.35, 0.9])!)
                ctx.fill(CGRect(x: 90, y: 120, width: 170, height: 170))
                ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.65, 0.95, 0.9])!)
                ctx.fill(CGRect(x: 340, y: 120, width: 170, height: 170))
            }

            drawExtra(ctx)

            guard let cgImage = ctx.makeImage() else {
                throw ImageProcessingError.invalidImageData
            }
            return try ImageBuffer(cgImage: cgImage)
        }

        let clean = try render { _ in }

        let calibration = try render { ctx in
            // Convert top-left targetRect into CGContext bottom-left Y coordinates.
            let cgRect = CGRect(
                x: Double(targetRect.x),
                y: Double(screenH - targetRect.maxY),
                width: Double(targetRect.width),
                height: Double(targetRect.height)
            )
            let path = CGPath(
                roundedRect: cgRect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()

            let halfW = cgRect.width / 2.0
            let halfH = cgRect.height / 2.0

            // Top-Left in visual coordinates == higher CG Y half!
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 0, 1, 1])!) // Magenta
            ctx.fill(CGRect(x: cgRect.minX, y: cgRect.minY + halfH, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 1, 1, 1])!) // Cyan
            ctx.fill(CGRect(x: cgRect.minX + halfW, y: cgRect.minY + halfH, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 0, 1])!) // Yellow
            ctx.fill(CGRect(x: cgRect.minX, y: cgRect.minY, width: halfW, height: halfH))

            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 1, 0, 1])!) // Green
            ctx.fill(CGRect(x: cgRect.minX + halfW, y: cgRect.minY, width: halfW, height: halfH))

            // Draw simulated dark pill badge inside the inner 44% x 28% area.
            let badgeW = cgRect.width * 0.42
            let badgeH = cgRect.height * 0.24
            let badgeRect = CGRect(
                x: cgRect.midX - badgeW / 2.0,
                y: cgRect.midY - badgeH / 2.0,
                width: badgeW,
                height: badgeH
            )
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.08, 0.08, 0.1, 0.92])!)
            ctx.fill(badgeRect)

            ctx.restoreGState()
        }

        return (clean, calibration)
    }

    @Test("Detects exact top, middle, and bottom Medium widget rects across iPhone sizes")
    func detectsAllMediumSlotsExactly() throws {
        let cases: [(w: Int, h: Int, rect: PixelRect, p3: Bool)] = [
            (1179, 2556, PixelRect(x: 82, y: 246, width: 1014, height: 474), false),
            (1290, 2796, PixelRect(x: 99, y: 891, width: 1092, height: 510), true),
            (1320, 2868, PixelRect(x: 96, y: 1560, width: 1128, height: 528), true),
            (750, 1334, PixelRect(x: 54, y: 60, width: 642, height: 296), false)
        ]

        for c in cases {
            let pair = try makeSyntheticScreenshots(
                screenW: c.w,
                screenH: c.h,
                targetRect: c.rect,
                cornerRadius: c.w > 1000 ? 60 : 40,
                useDisplayP3: c.p3
            )

            // Test standalone calibration detection (no clean background passed).
            let soloResult = try CalibrationDetector.detect(in: pair.calibration)
            #expect(abs(soloResult.rect.x - c.rect.x) <= 2, "Solo x mismatch for \(c.w)x\(c.h): got \(soloResult.rect), expected \(c.rect)")
            #expect(abs(soloResult.rect.y - c.rect.y) <= 2, "Solo y mismatch for \(c.w)x\(c.h): got \(soloResult.rect), expected \(c.rect)")
            #expect(abs(soloResult.rect.width - c.rect.width) <= 3, "Solo w mismatch for \(c.w)x\(c.h): got \(soloResult.rect), expected \(c.rect)")
            #expect(abs(soloResult.rect.height - c.rect.height) <= 3, "Solo h mismatch for \(c.w)x\(c.h): got \(soloResult.rect), expected \(c.rect)")
            #expect(soloResult.confidence >= 0.95)
            #expect(!soloResult.usedBackgroundDiff)

            // Test calibration detection with clean wallpaper diff support.
            let diffResult = try CalibrationDetector.detect(in: pair.calibration, cleanWallpaper: pair.clean)
            #expect(abs(diffResult.rect.x - c.rect.x) <= 2, "Diff x mismatch for \(c.w)x\(c.h): got \(diffResult.rect), expected \(c.rect)")
            #expect(abs(diffResult.rect.y - c.rect.y) <= 2, "Diff y mismatch for \(c.w)x\(c.h): got \(diffResult.rect), expected \(c.rect)")
            #expect(abs(diffResult.rect.width - c.rect.width) <= 3, "Diff w mismatch for \(c.w)x\(c.h): got \(diffResult.rect), expected \(c.rect)")
            #expect(abs(diffResult.rect.height - c.rect.height) <= 3, "Diff h mismatch for \(c.w)x\(c.h): got \(diffResult.rect), expected \(c.rect)")
            #expect(diffResult.usedBackgroundDiff)
        }
    }

    @Test("Throws markerNotFound on blank wallpaper screenshot")
    func throwsWhenMarkerMissing() throws {
        let pair = try makeSyntheticScreenshots(
            screenW: 1179,
            screenH: 2556,
            targetRect: PixelRect(x: 82, y: 246, width: 1014, height: 474)
        )
        #expect(throws: CalibrationDetectionError.markerNotFound) {
            _ = try CalibrationDetector.detect(in: pair.clean)
        }
    }

    @Test("End-to-end detect and crop seamlessly restores underlying wallpaper inside widget bounds")
    func endToEndMaskingMatchesCleanWallpaper() throws {
        let target = PixelRect(x: 99, y: 891, width: 1092, height: 510)
        let pair = try makeSyntheticScreenshots(
            screenW: 1290,
            screenH: 2796,
            targetRect: target,
            cornerRadius: 64,
            useDisplayP3: true,
            addIconsAndWallpaperNoise: false
        )

        let detected = try CalibrationDetector.detect(in: pair.calibration, cleanWallpaper: pair.clean)
        let cleanPNG = try pair.clean.pngData()
        let croppedPNG = try WallpaperCropper.cropPNG(from: cleanPNG, rect: detected.rect)
        let cropped = try ImageBuffer(data: croppedPNG)

        #expect(cropped.width == detected.rect.width)
        #expect(cropped.height == detected.rect.height)

        // Every interior pixel of the cropped mask must exactly match the clean wallpaper at that coordinate.
        var maxChannelError = 0.0
        for sy in stride(from: 4, to: cropped.height - 4, by: 12) {
            for sx in stride(from: 4, to: cropped.width - 4, by: 16) {
                let maskRGB = cropped.rgb(x: sx, y: sy)
                let wallRGB = pair.clean.rgb(x: detected.rect.x + sx, y: detected.rect.y + sy)
                let err = max(
                    abs(maskRGB.r - wallRGB.r),
                    max(abs(maskRGB.g - wallRGB.g), abs(maskRGB.b - wallRGB.b))
                )
                maxChannelError = max(maxChannelError, err)
            }
        }
        #expect(maxChannelError < 0.01, "Expected seamless pixel match, got maxChannelError=\(maxChannelError)")
    }
}
