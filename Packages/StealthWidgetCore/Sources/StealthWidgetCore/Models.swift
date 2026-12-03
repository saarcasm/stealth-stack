import CoreGraphics
import Foundation

/// Shared identifiers used across the companion app, WidgetKit extension, and core package.
public enum StealthWidgetConstants {
    /// App Group identifier shared between `StealthStackApp` and `StealthStackWidget`.
    /// Update this identifier alongside both `.entitlements` files if you change your bundle prefix.
    public static let appGroupIdentifier = "group.com.stealthstack.shared"

    /// WidgetKit kind string matching `StealthCoverWidget`.
    public static let widgetKind = "StealthStackCoverWidget"
}

/// Supported Medium (4x2) Home Screen widget slots on iPhone.
public enum WidgetSlot: String, CaseIterable, Codable, Sendable, Identifiable {
    case top
    case middle
    case bottom

    public var id: String { rawValue }

    /// Human-readable slot name shown in the UI and Widget configuration sheet.
    public var displayName: String {
        switch self {
        case .top: return "Top"
        case .middle: return "Middle"
        case .bottom: return "Bottom"
        }
    }

    /// Short description of where this Medium slot sits on the Home Screen grid.
    public var subtitle: String {
        switch self {
        case .top: return "Upper Medium (4x2) slot"
        case .middle: return "Center Medium (4x2) slot"
        case .bottom: return "Lower Medium (4x2) slot"
        }
    }
}

/// Controls whether the widget renders the invisible wallpaper slice or the calibration pattern.
public enum SlotRenderMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case stealth
    case calibration

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stealth: return "Invisible Cover"
        case .calibration: return "Calibration Marker"
        }
    }
}

/// Exact integer pixel rectangle in top-left image coordinate space (`0,0` at top-left of screenshot).
public struct PixelRect: Codable, Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    public var isValid: Bool { width > 0 && height > 0 }

    /// Returns a new rectangle clamped inside an image of `imageWidth` by `imageHeight`.
    public func clamped(toWidth imageWidth: Int, height imageHeight: Int) -> PixelRect {
        guard imageWidth > 0, imageHeight > 0 else {
            return PixelRect(x: 0, y: 0, width: 0, height: 0)
        }
        let clampedX = max(0, min(x, imageWidth - 1))
        let clampedY = max(0, min(y, imageHeight - 1))
        let clampedW = max(1, min(width, imageWidth - clampedX))
        let clampedH = max(1, min(height, imageHeight - clampedY))
        return PixelRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }

    /// Applies integer pixel offsets (`dx`, `dy`, `dw`, `dh`) cleanly.
    public func offsetting(dx: Int = 0, dy: Int = 0, dw: Int = 0, dh: Int = 0) -> PixelRect {
        PixelRect(
            x: x + dx,
            y: y + dy,
            width: max(1, width + dw),
            height: max(1, height + dh)
        )
    }
}

/// Fine-tuning nudge values in pixels relative to the base detected/preset rect.
public struct PixelOffset: Codable, Equatable, Hashable, Sendable {
    public var dx: Int
    public var dy: Int
    public var dw: Int
    public var dh: Int

    public static let zero = PixelOffset(dx: 0, dy: 0, dw: 0, dh: 0)

    public init(dx: Int = 0, dy: Int = 0, dw: Int = 0, dh: Int = 0) {
        self.dx = dx
        self.dy = dy
        self.dw = dw
        self.dh = dh
    }
}

/// Source of the mapped bounding box for a widget slot.
public enum MappingSource: String, Codable, Sendable {
    case autoCalibrated
    case devicePreset
    case manual

    public var displayName: String {
        switch self {
        case .autoCalibrated: return "Auto-Calibrated"
        case .devicePreset: return "Device Preset"
        case .manual: return "Manual"
        }
    }
}

/// Result returned by `CalibrationDetector`.
public struct CalibrationResult: Equatable, Sendable {
    public let rect: PixelRect
    /// Match confidence in `0.0 ... 1.0`. Values >= 0.85 indicate clean marker detection.
    public let confidence: Double
    /// Estimated widget corner radius in pixels.
    public let estimatedCornerRadius: Double
    /// Whether clean wallpaper diff refinement was applied.
    public let usedBackgroundDiff: Bool

    public init(
        rect: PixelRect,
        confidence: Double,
        estimatedCornerRadius: Double,
        usedBackgroundDiff: Bool
    ) {
        self.rect = rect
        self.confidence = confidence
        self.estimatedCornerRadius = estimatedCornerRadius
        self.usedBackgroundDiff = usedBackgroundDiff
    }
}

/// Persistent configuration saved per widget slot in the shared App Group container.
public struct SlotConfiguration: Codable, Equatable, Sendable {
    public var slot: WidgetSlot
    public var mode: SlotRenderMode
    public var baseRect: PixelRect?
    public var offset: PixelOffset
    public var mappingSource: MappingSource
    public var screenPixelWidth: Int
    public var screenPixelHeight: Int
    public var calibrationConfidence: Double?
    public var cornerRadiusPixels: Double
    public var updatedAt: Date

    public init(
        slot: WidgetSlot,
        mode: SlotRenderMode = .stealth,
        baseRect: PixelRect? = nil,
        offset: PixelOffset = .zero,
        mappingSource: MappingSource = .devicePreset,
        screenPixelWidth: Int = 0,
        screenPixelHeight: Int = 0,
        calibrationConfidence: Double? = nil,
        cornerRadiusPixels: Double = 60,
        updatedAt: Date = Date()
    ) {
        self.slot = slot
        self.mode = mode
        self.baseRect = baseRect
        self.offset = offset
        self.mappingSource = mappingSource
        self.screenPixelWidth = screenPixelWidth
        self.screenPixelHeight = screenPixelHeight
        self.calibrationConfidence = calibrationConfidence
        self.cornerRadiusPixels = cornerRadiusPixels
        self.updatedAt = updatedAt
    }

    /// Effective crop rectangle after applying user fine-tuning offsets and clamping to screenshot dimensions.
    public var effectiveRect: PixelRect? {
        guard let baseRect else { return nil }
        let shifted = baseRect.offsetting(
            dx: offset.dx,
            dy: offset.dy,
            dw: offset.dw,
            dh: offset.dh
        )
        if screenPixelWidth > 0, screenPixelHeight > 0 {
            return shifted.clamped(toWidth: screenPixelWidth, height: screenPixelHeight)
        }
        return shifted
    }
}

/// Root manifest written to the shared App Group directory.
public struct StealthStoreManifest: Codable, Equatable, Sendable {
    public var slots: [WidgetSlot: SlotConfiguration]
    public var hasCleanWallpaper: Bool
    public var wallpaperWidth: Int
    public var wallpaperHeight: Int

    public init(
        slots: [WidgetSlot: SlotConfiguration] = [:],
        hasCleanWallpaper: Bool = false,
        wallpaperWidth: Int = 0,
        wallpaperHeight: Int = 0
    ) {
        self.slots = slots
        self.hasCleanWallpaper = hasCleanWallpaper
        self.wallpaperWidth = wallpaperWidth
        self.wallpaperHeight = wallpaperHeight
    }

    public func configuration(for slot: WidgetSlot) -> SlotConfiguration {
        slots[slot] ?? SlotConfiguration(slot: slot)
    }
}
