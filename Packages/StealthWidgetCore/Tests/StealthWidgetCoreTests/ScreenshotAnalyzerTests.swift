import CoreGraphics
import Foundation
import Testing
@testable import StealthWidgetCore

@Suite("ScreenshotAnalyzer")
struct ScreenshotAnalyzerTests {
    private func renderSyntheticScreen(
        width: Int,
        height: Int,
        wallpaperMode: Int,
        calibrationRect: PixelRect? = nil,
        addBusyTextBoxes: Bool = false
    ) throws -> Data {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: info
        )!

        for y in 0..<height {
            let fy = Double(y) / Double(height)
            let (r, g, b): (CGFloat, CGFloat, CGFloat) = switch wallpaperMode {
            case 0:
                (CGFloat(0.15 + 0.25 * fy), CGFloat(0.02 + 0.05 * fy), CGFloat(0.05 + 0.08 * fy))
            default:
                (CGFloat(0.92), CGFloat(0.92), CGFloat(0.95))
            }
            ctx.setFillColor(CGColor(colorSpace: cs, components: [r, g, b, 1])!)
            ctx.fill(CGRect(x: 0, y: y, width: width, height: 1))
        }

        if addBusyTextBoxes {
            // Simulate sharp high-contrast app UI rows / icons across the screen.
            for row in 0..<18 {
                let ry = Int(Double(height) * 0.12) + row * 95
                for col in 0..<6 {
                    let rx = 70 + col * 165
                    ctx.setFillColor(CGColor(colorSpace: cs, components: [0.05, 0.05, 0.1, 1])!)
                    ctx.fill(CGRect(x: rx, y: ry, width: 95, height: 55))
                }
            }
        }

        if let rect = calibrationRect {
            let cgRect = CGRect(
                x: Double(rect.x),
                y: Double(height - rect.maxY),
                width: Double(rect.width),
                height: Double(rect.height)
            )
            let halfW = cgRect.width / 2
            let halfH = cgRect.height / 2
            ctx.setFillColor(CGColor(colorSpace: cs, components: [1, 0, 1, 1])!)
            ctx.fill(CGRect(x: cgRect.minX, y: cgRect.minY + halfH, width: halfW, height: halfH))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0, 1, 1, 1])!)
            ctx.fill(CGRect(x: cgRect.minX + halfW, y: cgRect.minY + halfH, width: halfW, height: halfH))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 0, 1])!)
            ctx.fill(CGRect(x: cgRect.minX, y: cgRect.minY, width: halfW, height: halfH))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0, 1, 0, 1])!)
            ctx.fill(CGRect(x: cgRect.minX + halfW, y: cgRect.minY, width: halfW, height: halfH))
        }

        let buf = try ImageBuffer(cgImage: ctx.makeImage()!)
        return try buf.pngData()
    }

    @Test("Identifies calibration shot and matching blank wallpaper while rejecting unrelated app screenshots")
    func matchesPairedScreenshotsAutomatically() throws {
        let w = 1179
        let h = 2556
        let target = PixelRect(x: 82, y: 246, width: 1014, height: 474)

        let unrelatedAppShot = try renderSyntheticScreen(width: w, height: h, wallpaperMode: 1, addBusyTextBoxes: true)
        let calibShot = try renderSyntheticScreen(width: w, height: h, wallpaperMode: 0, calibrationRect: target)
        let blankWallpaper = try renderSyntheticScreen(width: w, height: h, wallpaperMode: 0)

        let result = ScreenshotAnalyzer.analyze(
            candidates: [
                ScreenshotCandidate(id: "app-ui", data: unrelatedAppShot),
                ScreenshotCandidate(id: "calib-1", data: calibShot),
                ScreenshotCandidate(id: "blank-wall", data: blankWallpaper)
            ],
            expectedSize: (w, h)
        )

        #expect(result.calibrationID == "calib-1")
        #expect(result.cleanWallpaperID == "blank-wall")
        let detected = try #require(result.calibrationResult)
        #expect(abs(detected.rect.x - target.x) <= 2)
        #expect(abs(detected.rect.y - target.y) <= 2)
        #expect(abs(detected.rect.width - target.width) <= 3)
        #expect(abs(detected.rect.height - target.height) <= 3)
        #expect(detected.usedBackgroundDiff)
    }

    @Test("Identifies blank wallpaper alone and skips busy app UI screenshots")
    func selectsCleanWallpaperWithoutCalibrationShot() throws {
        let w = 1179
        let h = 2556
        let busyShot = try renderSyntheticScreen(width: w, height: h, wallpaperMode: 1, addBusyTextBoxes: true)
        let cleanShot = try renderSyntheticScreen(width: w, height: h, wallpaperMode: 0)

        let result = ScreenshotAnalyzer.analyze(
            candidates: [
                ScreenshotCandidate(id: "busy", data: busyShot),
                ScreenshotCandidate(id: "clean", data: cleanShot)
            ],
            expectedSize: (w, h)
        )

        #expect(result.calibrationID == nil)
        #expect(result.cleanWallpaperID == "clean")
    }
}
