import CoreGraphics
import Foundation
import Testing
@testable import StealthWidgetCore

@Suite("WallpaperCropper & Presets")
struct WallpaperCropperTests {
    @Test("Crops exact top-left coordinate region without flipping Y")
    func cropsCorrectTopLeftRegion() throws {
        // Construct a 100x200 image with distinct colors in top vs bottom half:
        // Top half (y: 0..<100 in top-left coords) = pure Red (255, 0, 0)
        // Bottom half (y: 100..<200 in top-left coords) = pure Blue (0, 0, 255)
        let w = 100
        let h = 200
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let idx = (y * w + x) * 4
                if y < 100 {
                    pixels[idx] = 255     // R
                    pixels[idx + 1] = 0   // G
                    pixels[idx + 2] = 0   // B
                } else {
                    pixels[idx] = 0
                    pixels[idx + 1] = 0
                    pixels[idx + 2] = 255
                }
                pixels[idx + 3] = 255
            }
        }
        let buffer = try ImageBuffer(width: w, height: h, pixels: pixels)
        let pngData = try buffer.pngData()

        // Crop from the TOP region (y: 20, height: 40) -> must be Red!
        let topSliceData = try WallpaperCropper.cropPNG(
            from: pngData,
            rect: PixelRect(x: 10, y: 20, width: 50, height: 40)
        )
        let topSlice = try ImageBuffer(data: topSliceData)
        #expect(topSlice.width == 50)
        #expect(topSlice.height == 40)
        let topSample = topSlice.rgb(x: 25, y: 20)
        #expect(topSample.r > 0.95 && topSample.b < 0.05)

        // Crop from the BOTTOM region (y: 120, height: 40) -> must be Blue!
        let botSliceData = try WallpaperCropper.cropPNG(
            from: pngData,
            rect: PixelRect(x: 10, y: 120, width: 50, height: 40)
        )
        let botSlice = try ImageBuffer(data: botSliceData)
        let botSample = botSlice.rgb(x: 25, y: 20)
        #expect(botSample.b > 0.95 && botSample.r < 0.05)
    }

    @Test("Preset catalog matches known and proportional screen dimensions")
    func matchesPresetsCleanly() {
        let exact = DevicePresetCatalog.bestMatch(pixelWidth: 1179, pixelHeight: 2556)
        #expect(exact.isExactMatch)
        #expect(exact.preset.rect(for: .top).y < exact.preset.rect(for: .middle).y)
        #expect(exact.preset.rect(for: .middle).y < exact.preset.rect(for: .bottom).y)

        let fallback = DevicePresetCatalog.bestMatch(pixelWidth: 1400, pixelHeight: 3040)
        #expect(!fallback.isExactMatch)
        #expect(fallback.preset.rect(for: .bottom).maxY <= 3040)
    }
}
