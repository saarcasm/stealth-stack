import Foundation
import Testing
@testable import StealthWidgetCore

@Suite("AppGroupStore")
struct AppGroupStoreTests {
    @Test("Persists manifest, clean wallpaper, and regenerates exact slot PNG slices")
    func persistsAndRegeneratesSlices() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StealthStoreTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AppGroupStore(directoryURL: tempDir)

        // Create a 300x600 gradient image.
        let w = 300
        let h = 600
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let idx = (y * w + x) * 4
                pixels[idx] = UInt8((x * 255) / w)
                pixels[idx + 1] = UInt8((y * 255) / h)
                pixels[idx + 2] = 180
                pixels[idx + 3] = 255
            }
        }
        let sourceData = try ImageBuffer(width: w, height: h, pixels: pixels).pngData()
        let dims = try store.saveCleanWallpaper(sourceData)
        #expect(dims.width == 300 && dims.height == 600)

        let config = SlotConfiguration(
            slot: .middle,
            mode: .stealth,
            baseRect: PixelRect(x: 20, y: 200, width: 260, height: 120),
            offset: PixelOffset(dx: 2, dy: -4, dw: 0, dh: 0),
            mappingSource: .autoCalibrated,
            screenPixelWidth: w,
            screenPixelHeight: h,
            calibrationConfidence: 0.99,
            cornerRadiusPixels: 28
        )

        let sliceData = try store.regenerateSlice(for: config)
        let loadedSlice = try #require(store.loadSliceData(for: .middle))
        #expect(sliceData == loadedSlice)

        let decodedSlice = try ImageBuffer(data: loadedSlice)
        #expect(decodedSlice.width == 260)
        #expect(decodedSlice.height == 120)

        let manifest = store.loadManifest()
        #expect(manifest.hasCleanWallpaper)
        #expect(manifest.configuration(for: .middle).effectiveRect == PixelRect(x: 22, y: 196, width: 260, height: 120))
    }
}
