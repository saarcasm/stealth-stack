import Foundation
import Observation
import StealthWidgetCore
import UIKit
import WidgetKit

@Observable
@MainActor
final class StealthAppModel {
    private enum PreferenceKeys {
        static let autoScanOnOpen = "stealthstack.autoScanOnOpen"
        static let lastProcessedAssetID = "stealthstack.lastProcessedAssetID"
    }

    private let store = AppGroupStore()
    private let defaults = UserDefaults.standard

    var selectedSlot: WidgetSlot = .top {
        didSet { refreshSelectedSlotPreview() }
    }
    var manifest: StealthStoreManifest
    var cleanWallpaperImage: UIImage?
    var selectedSliceImage: UIImage?
    var selectedPresetID: String = DevicePresetCatalog.all.first?.id ?? "1179x2556"
    var isPresetExactMatch: Bool = true
    var showGuideOutline: Bool = true
    var autoScanOnOpen: Bool {
        didSet { defaults.set(autoScanOnOpen, forKey: PreferenceKeys.autoScanOnOpen) }
    }
    var isProcessing: Bool = false
    var statusMessage: String?
    var errorMessage: String?

    init() {
        let loaded = store.loadManifest()
        self.manifest = loaded
        self.autoScanOnOpen = defaults.bool(forKey: PreferenceKeys.autoScanOnOpen)
        if let wallpaperData = store.loadCleanWallpaperData() {
            self.cleanWallpaperImage = UIImage(data: wallpaperData)
            let match = DevicePresetCatalog.bestMatch(
                pixelWidth: loaded.wallpaperWidth,
                pixelHeight: loaded.wallpaperHeight
            )
            self.selectedPresetID = match.preset.id
            self.isPresetExactMatch = match.isExactMatch
        }
        refreshSelectedSlotPreview()
    }

    var activeConfiguration: SlotConfiguration {
        manifest.configuration(for: selectedSlot)
    }

    var isCalibrationModeActive: Bool {
        activeConfiguration.mode == .calibration
    }

    var isAppGroupActive: Bool {
        store.isUsingSharedAppGroup
    }

    var availablePresets: [DevicePreset] {
        var presets = DevicePresetCatalog.all
        if manifest.hasCleanWallpaper {
            let match = DevicePresetCatalog.bestMatch(
                pixelWidth: manifest.wallpaperWidth,
                pixelHeight: manifest.wallpaperHeight
            )
            if !match.isExactMatch {
                presets.insert(match.preset, at: 0)
            }
        }
        return presets
    }

    func refreshSelectedSlotPreview() {
        if let sliceData = store.loadSliceData(for: selectedSlot) {
            selectedSliceImage = UIImage(data: sliceData)
        } else {
            selectedSliceImage = nil
        }
    }

    /// Refreshes local manifest state from disk (for example after an Apple Shortcut updated it in background).
    func reloadFromStore() {
        manifest = store.loadManifest()
        if let wallpaperData = store.loadCleanWallpaperData() {
            cleanWallpaperImage = UIImage(data: wallpaperData)
        }
        refreshSelectedSlotPreview()
    }

    // MARK: - Auto-Scan Recent Screenshots

    func autoScanRecentScreenshots() async {
        guard !isProcessing else { return }
        isProcessing = true
        errorMessage = nil
        statusMessage = nil
        defer { isProcessing = false }

        let targetSize = currentScreenPixelSize()
        let slot = selectedSlot
        let storeRef = store

        do {
            let outcome = try await Task.detached(priority: .userInitiated) {
                try await StealthProcessingService.autoScanRecentScreenshots(
                    for: slot,
                    targetPixelSize: targetSize,
                    store: storeRef
                )
            }.value

            if let matchedID = outcome.newestMatchedAssetID {
                defaults.set(matchedID, forKey: PreferenceKeys.lastProcessedAssetID)
            }
            reloadFromStore()
            if let presetID = DevicePresetCatalog.all.first(where: {
                $0.pixelWidth == manifest.wallpaperWidth && $0.pixelHeight == manifest.wallpaperHeight
            })?.id {
                selectedPresetID = presetID
                isPresetExactMatch = true
            }

            var summary: [String] = []
            if let dims = outcome.wallpaperDimensions {
                summary.append("wallpaper updated (\(dims.width)×\(dims.height)px)")
            }
            if let result = outcome.calibrationResult {
                let pct = Int((result.confidence * 100).rounded())
                summary.append("\(slot.displayName) locked to \(result.rect.width)×\(result.rect.height)px (\(pct)% confidence)")
            }
            statusMessage = "Auto-Scan complete: \(summary.joined(separator: " • "))."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func handleSceneDidBecomeActive() async {
        reloadFromStore()
        guard autoScanOnOpen, !isProcessing else { return }
        let targetSize = currentScreenPixelSize()
        guard let newestID = ScreenshotLibraryService.newestMatchingScreenshotIdentifier(targetPixelSize: targetSize) else {
            return
        }
        let lastID = defaults.string(forKey: PreferenceKeys.lastProcessedAssetID)
        guard newestID != lastID else { return }

        await autoScanRecentScreenshots()
        // Mark the newest screenshot seen so we don't re-scan unrelated screenshots repeatedly.
        defaults.set(newestID, forKey: PreferenceKeys.lastProcessedAssetID)
    }

    // MARK: - Step 1: Import Clean Wallpaper

    func importCleanWallpaper(rawData: Data) async {
        isProcessing = true
        errorMessage = nil
        statusMessage = nil
        defer { isProcessing = false }

        do {
            let storeRef = store
            let result = try await Task.detached(priority: .userInitiated) {
                try StealthProcessingService.applyCleanWallpaper(rawData: rawData, store: storeRef)
            }.value

            manifest = result.manifest
            cleanWallpaperImage = UIImage(data: result.normalizedData)
            selectedPresetID = result.preset.id
            isPresetExactMatch = result.exact
            refreshSelectedSlotPreview()
            statusMessage = result.exact
                ? "Wallpaper imported (\(result.preset.name)). Run Calibration Marker for exact pixel alignment."
                : "Wallpaper imported (\(manifest.wallpaperWidth)×\(manifest.wallpaperHeight)px). Use Calibration Marker to lock exact pixel bounds."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Step 2: Calibration Mode & Auto-Detection

    func setCalibrationMode(_ enabled: Bool) {
        errorMessage = nil
        do {
            manifest = try StealthProcessingService.setCalibrationMode(enabled, slot: selectedSlot, store: store)
            statusMessage = enabled
                ? "Calibration Marker enabled for \(selectedSlot.displayName) slot. Take a screenshot on your Home Screen and import or auto-scan it."
                : "\(selectedSlot.displayName) slot switched back to Invisible Cover."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importCalibrationScreenshot(rawData: Data) async {
        isProcessing = true
        errorMessage = nil
        statusMessage = nil
        defer { isProcessing = false }

        do {
            let slot = selectedSlot
            let storeRef = store

            let outcome = try await Task.detached(priority: .userInitiated) {
                try StealthProcessingService.applyCalibrationScreenshot(rawData: rawData, slot: slot, store: storeRef)
            }.value

            manifest = outcome.manifest
            refreshSelectedSlotPreview()
            let detection = outcome.result
            let pct = Int((detection.confidence * 100).rounded())
            if manifest.hasCleanWallpaper {
                statusMessage = "Exact area locked for \(selectedSlot.displayName): \(detection.rect.width)×\(detection.rect.height)px at (\(detection.rect.x), \(detection.rect.y)) • \(pct)% confidence."
            } else {
                statusMessage = "Exact area locked (\(detection.rect.width)×\(detection.rect.height)px, \(pct)% confidence). Import your blank wallpaper to generate the mask."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Presets & 1px Fine Tuning

    func applyPreset(_ preset: DevicePreset) {
        errorMessage = nil
        var config = activeConfiguration
        let w = manifest.wallpaperWidth > 0 ? manifest.wallpaperWidth : preset.pixelWidth
        let h = manifest.wallpaperHeight > 0 ? manifest.wallpaperHeight : preset.pixelHeight
        config.baseRect = preset.rect(for: selectedSlot).clamped(toWidth: w, height: h)
        config.offset = .zero
        config.mappingSource = .devicePreset
        config.calibrationConfidence = nil
        config.cornerRadiusPixels = preset.cornerRadiusPixels
        config.screenPixelWidth = w
        config.screenPixelHeight = h
        selectedPresetID = preset.id
        persistAndRegenerate(config, reloadWidget: true)
        statusMessage = "Applied \(preset.name) preset for \(selectedSlot.displayName) slot."
    }

    func nudge(dx: Int = 0, dy: Int = 0, dw: Int = 0, dh: Int = 0) {
        var config = activeConfiguration
        guard config.baseRect != nil else { return }
        config.offset = PixelOffset(
            dx: config.offset.dx + dx,
            dy: config.offset.dy + dy,
            dw: config.offset.dw + dw,
            dh: config.offset.dh + dh
        )
        persistAndRegenerate(config, reloadWidget: true)
    }

    func resetOffsets() {
        var config = activeConfiguration
        config.offset = .zero
        persistAndRegenerate(config, reloadWidget: true)
        statusMessage = "Reset pixel offsets for \(selectedSlot.displayName) slot."
    }

    private func persistAndRegenerate(_ config: SlotConfiguration, reloadWidget: Bool) {
        do {
            if manifest.hasCleanWallpaper {
                try store.regenerateSlice(for: config)
            } else {
                try store.updateConfiguration(config)
            }
            manifest = store.loadManifest()
            refreshSelectedSlotPreview()
            if reloadWidget {
                StealthProcessingService.reloadWidgets()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func currentScreenPixelSize() -> (width: Int, height: Int)? {
        let size = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?
            .screen
            .nativeBounds
            .size
        guard let size, size.width > 0, size.height > 0 else { return nil }
        let w = Int(min(size.width, size.height).rounded())
        let h = Int(max(size.width, size.height).rounded())
        return (w, h)
    }
}
