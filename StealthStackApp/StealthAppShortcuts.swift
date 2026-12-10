import AppIntents
import Foundation
import StealthWidgetCore

enum ShortcutSlotOption: String, AppEnum, Sendable {
    case top
    case middle
    case bottom

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Widget Slot")

    static let caseDisplayRepresentations: [ShortcutSlotOption: DisplayRepresentation] = [
        .top: DisplayRepresentation(title: "Top", subtitle: "Upper Medium (4×2) slot"),
        .middle: DisplayRepresentation(title: "Middle", subtitle: "Center Medium (4×2) slot"),
        .bottom: DisplayRepresentation(title: "Bottom", subtitle: "Lower Medium (4×2) slot")
    ]

    var coreSlot: WidgetSlot {
        switch self {
        case .top: .top
        case .middle: .middle
        case .bottom: .bottom
        }
    }
}

/// Apple Shortcuts action: pass a blank Home Screen screenshot (e.g., from Shortcuts' "Take Screenshot")
/// to update the clean wallpaper and re-crop all Stealth Stack widget slices automatically.
struct SetWallpaperFromShortcutIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Stealth Wallpaper from Screenshot"
    static let description = IntentDescription("Updates the Stealth Stack background from a clean Home Screen screenshot and refreshes your widgets.")

    @Parameter(title: "Home Screen Screenshot")
    var screenshot: IntentFile

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let applied = try StealthProcessingService.applyCleanWallpaper(rawData: screenshot.data)
        return .result(
            dialog: "Updated Stealth Stack wallpaper (\(applied.manifest.wallpaperWidth)×\(applied.manifest.wallpaperHeight)px) and refreshed widgets."
        )
    }
}

/// Apple Shortcuts action: pass a screenshot showing the 4-Quadrant Calibration Marker to lock exact widget bounds.
struct CalibrateFromShortcutIntent: AppIntent {
    static let title: LocalizedStringResource = "Auto-Calibrate Stealth Slot"
    static let description = IntentDescription("Detects the 4-quadrant Calibration Marker in a screenshot, locks exact pixel bounds, and switches the widget back to Invisible Cover.")

    @Parameter(title: "Calibration Screenshot")
    var screenshot: IntentFile

    @Parameter(title: "Home Screen Slot", default: .top)
    var slot: ShortcutSlotOption

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try StealthProcessingService.applyCalibrationScreenshot(
            rawData: screenshot.data,
            slot: slot.coreSlot
        )
        let r = outcome.result.rect
        let pct = Int((outcome.result.confidence * 100).rounded())
        return .result(
            dialog: "Locked \(slot.coreSlot.displayName) slot to \(r.width)×\(r.height)px at (\(r.x), \(r.y)) with \(pct)% confidence."
        )
    }
}

/// Apple Shortcuts action: scans recent Photos screenshots automatically and applies wallpaper/calibration updates.
struct AutoScanScreenshotsIntent: AppIntent {
    static let title: LocalizedStringResource = "Auto-Scan Recent Screenshots"
    static let description = IntentDescription("Automatically scans your Screenshots album for a new Calibration Marker or blank Home Screen wallpaper and updates the widget.")

    @Parameter(title: "Target Slot", default: .top)
    var slot: ShortcutSlotOption

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try await StealthProcessingService.autoScanRecentScreenshots(
            for: slot.coreSlot,
            targetPixelSize: nil
        )
        var parts: [String] = []
        if let dims = outcome.wallpaperDimensions {
            parts.append("updated wallpaper (\(dims.width)×\(dims.height)px)")
        }
        if let result = outcome.calibrationResult {
            parts.append("locked \(slot.coreSlot.displayName) slot (\(result.rect.width)×\(result.rect.height)px)")
        }
        return .result(dialog: "Stealth Stack \(parts.joined(separator: " and ")).")
    }
}

/// Apple Shortcuts action: switches a slot between Calibration Marker and Invisible Cover mode.
struct ToggleCalibrationMarkerIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Calibration Marker Mode"
    static let description = IntentDescription("Turns the 4-color Calibration Marker on or off for a Stealth Stack widget slot.")

    @Parameter(title: "Home Screen Slot", default: .top)
    var slot: ShortcutSlotOption

    @Parameter(title: "Show Calibration Marker", default: true)
    var enabled: Bool

    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try StealthProcessingService.setCalibrationMode(enabled, slot: slot.coreSlot)
        let state = enabled ? "Calibration Marker" : "Invisible Cover"
        return .result(dialog: "Switched \(slot.coreSlot.displayName) slot to \(state).")
    }
}

struct StealthAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AutoScanScreenshotsIntent(),
            phrases: [
                "Scan screenshots in \(.applicationName)",
                "Update widget background in \(.applicationName)"
            ],
            shortTitle: "Auto-Scan Screenshots",
            systemImageName: "sparkles.rectangle.stack"
        )
        AppShortcut(
            intent: ToggleCalibrationMarkerIntent(),
            phrases: [
                "Toggle calibration marker in \(.applicationName)"
            ],
            shortTitle: "Toggle Calibration Marker",
            systemImageName: "viewfinder"
        )
    }
}
