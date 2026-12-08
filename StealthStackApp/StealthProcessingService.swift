import Foundation
import StealthWidgetCore
import UIKit
import WidgetKit

struct AutoScanOutcome: Sendable {
    let updatedWallpaper: Bool
    let calibratedSlot: WidgetSlot?
    let calibrationResult: CalibrationResult?
    let wallpaperDimensions: (width: Int, height: Int)?
    let newestMatchedAssetID: String?
    let scannedCount: Int
}

enum AutoScanError: Error, LocalizedError, Sendable {
    case nothingNewDetected(Int)

    var errorDescription: String? {
        switch self {
        case .nothingNewDetected(let count):
            return "Scanned \(count) recent screenshot(s), but didn't find a new Calibration Marker or blank Home Screen screenshot. Make sure your blank page has no icons."
        }
    }
}

/// Shared image normalization, cropping, calibration, and auto-scan logic used by both the UI and Apple Shortcuts `AppIntent`s.
enum StealthProcessingService {
    /// Saves a clean Home Screen wallpaper screenshot and regenerates all configured widget slot slices.
    static func applyCleanWallpaper(
        rawData: Data,
        store: AppGroupStore = AppGroupStore()
    ) throws -> (manifest: StealthStoreManifest, preset: DevicePreset, exact: Bool, normalizedData: Data) {
        let normalizedData = normalizedPNGData(from: rawData) ?? rawData
        let dims = try store.saveCleanWallpaper(normalizedData)
        let match = DevicePresetCatalog.bestMatch(pixelWidth: dims.width, pixelHeight: dims.height)
        var currentManifest = store.loadManifest()

        for slot in WidgetSlot.allCases {
            var config = currentManifest.configuration(for: slot)
            let sameResolution = (config.screenPixelWidth == dims.width && config.screenPixelHeight == dims.height)
            config.screenPixelWidth = dims.width
            config.screenPixelHeight = dims.height
            // Preserve existing auto-calibrated rect if dimensions still match; otherwise populate preset.
            if config.baseRect == nil || config.mappingSource == .devicePreset || !sameResolution {
                config.baseRect = match.preset.rect(for: slot)
                config.offset = .zero
                config.mappingSource = .devicePreset
                config.cornerRadiusPixels = match.preset.cornerRadiusPixels
                config.calibrationConfidence = nil
            }
            try store.regenerateSlice(for: config)
            currentManifest.slots[slot] = config
        }

        reloadWidgets()
        return (store.loadManifest(), match.preset, match.isExactMatch, normalizedData)
    }

    /// Runs `CalibrationDetector` on a calibration screenshot, locks exact bounds for `slot`, switches back to `.stealth`,
    /// and regenerates the slot slice if a clean wallpaper is present.
    static func applyCalibrationScreenshot(
        rawData: Data,
        slot: WidgetSlot,
        store: AppGroupStore = AppGroupStore()
    ) throws -> (result: CalibrationResult, manifest: StealthStoreManifest) {
        let normalizedCalibData = normalizedPNGData(from: rawData) ?? rawData
        let cleanData = store.loadCleanWallpaperData()

        let calibBuffer = try ImageBuffer(data: normalizedCalibData)
        let cleanBuffer = try cleanData.map { try ImageBuffer(data: $0) }
        let result = try CalibrationDetector.detect(in: calibBuffer, cleanWallpaper: cleanBuffer)

        var config = store.configuration(for: slot)
        config.baseRect = result.rect
        config.offset = .zero
        config.mappingSource = .autoCalibrated
        config.mode = .stealth
        config.screenPixelWidth = calibBuffer.width
        config.screenPixelHeight = calibBuffer.height
        config.calibrationConfidence = result.confidence
        config.cornerRadiusPixels = result.estimatedCornerRadius

        if store.loadCleanWallpaperData() != nil {
            try store.regenerateSlice(for: config)
        } else {
            try store.updateConfiguration(config)
        }

        reloadWidgets()
        return (result, store.loadManifest())
    }

    /// Toggles Calibration Marker vs Invisible Cover for `slot` and reloads WidgetKit.
    static func setCalibrationMode(
        _ enabled: Bool,
        slot: WidgetSlot,
        store: AppGroupStore = AppGroupStore()
    ) throws -> StealthStoreManifest {
        var config = store.configuration(for: slot)
        config.mode = enabled ? .calibration : .stealth
        try store.updateConfiguration(config)
        reloadWidgets()
        return store.loadManifest()
    }

    /// Scans recent Photos screenshots, automatically pairing any Calibration Marker and/or Blank Wallpaper screenshots.
    static func autoScanRecentScreenshots(
        for slot: WidgetSlot,
        targetPixelSize: (width: Int, height: Int)?,
        store: AppGroupStore = AppGroupStore()
    ) async throws -> AutoScanOutcome {
        let candidates = try await ScreenshotLibraryService.fetchRecentCandidates(
            limit: 8,
            targetPixelSize: targetPixelSize
        )

        let existingCleanBuffer = store.loadCleanWallpaperData().flatMap { try? ImageBuffer(data: $0) }
        let normalizedCandidates = candidates.map {
            ScreenshotCandidate(id: $0.id, data: normalizedPNGData(from: $0.data) ?? $0.data)
        }

        let scan = ScreenshotAnalyzer.analyze(
            candidates: normalizedCandidates,
            expectedSize: targetPixelSize,
            existingCleanWallpaper: existingCleanBuffer
        )

        var updatedWallpaper = false
        var wallpaperDims: (width: Int, height: Int)?
        if let cleanData = scan.cleanWallpaperData {
            let applied = try applyCleanWallpaper(rawData: cleanData, store: store)
            updatedWallpaper = true
            wallpaperDims = (applied.manifest.wallpaperWidth, applied.manifest.wallpaperHeight)
        }

        var calibratedResult: CalibrationResult?
        if let calibData = scan.calibrationData {
            let calibrated = try applyCalibrationScreenshot(rawData: calibData, slot: slot, store: store)
            calibratedResult = calibrated.result
        }

        guard updatedWallpaper || calibratedResult != nil else {
            throw AutoScanError.nothingNewDetected(scan.scannedCount)
        }

        let newestMatchedID = scan.calibrationID ?? scan.cleanWallpaperID
        return AutoScanOutcome(
            updatedWallpaper: updatedWallpaper,
            calibratedSlot: calibratedResult != nil ? slot : nil,
            calibrationResult: calibratedResult,
            wallpaperDimensions: wallpaperDims,
            newestMatchedAssetID: newestMatchedID,
            scannedCount: scan.scannedCount
        )
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: StealthWidgetConstants.widgetKind)
    }

    /// Ensures images with non-`.up` EXIF orientation are flattened to top-left pixel order before cropping.
    static func normalizedPNGData(from rawData: Data) -> Data? {
        guard let uiImage = UIImage(data: rawData) else { return nil }
        if uiImage.imageOrientation == .up {
            return rawData
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: uiImage.size, format: format)
        let rendered = renderer.image { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: uiImage.size))
        }
        return rendered.pngData()
    }
}
