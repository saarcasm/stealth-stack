import Foundation

/// Layout geometry for a known iPhone screen resolution, providing approximate Medium (4x2) slot rects.
/// Because iOS 18+ Small vs. Large icon sizing and Display Zoom shift widget coordinates slightly,
/// users can refine any preset using 1-tap Auto-Calibration or manual 1px sliders.
public struct DevicePreset: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let scale: Int
    public let mediumWidth: Int
    public let mediumHeight: Int
    public let topY: Int
    public let rowPitchY: Int
    public let cornerRadiusPixels: Double

    public init(
        id: String,
        name: String,
        pixelWidth: Int,
        pixelHeight: Int,
        scale: Int,
        mediumWidth: Int,
        mediumHeight: Int,
        topY: Int,
        rowPitchY: Int,
        cornerRadiusPixels: Double
    ) {
        self.id = id
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scale = scale
        self.mediumWidth = mediumWidth
        self.mediumHeight = mediumHeight
        self.topY = topY
        self.rowPitchY = rowPitchY
        self.cornerRadiusPixels = cornerRadiusPixels
    }

    /// Computes the centered Medium (4x2) pixel rectangle for the given `slot`.
    public func rect(for slot: WidgetSlot) -> PixelRect {
        let rowIndex: Int = switch slot {
        case .top: 0
        case .middle: 1
        case .bottom: 2
        }
        let x = (pixelWidth - mediumWidth) / 2
        let y = topY + rowIndex * rowPitchY
        return PixelRect(x: x, y: y, width: mediumWidth, height: mediumHeight)
            .clamped(toWidth: pixelWidth, height: pixelHeight)
    }
}

/// Built-in catalog of iPhone screen resolutions and fallback proportional heuristic.
public enum DevicePresetCatalog {
    public static let all: [DevicePreset] = [
        DevicePreset(
            id: "1320x2868",
            name: "iPhone 16 Pro Max (6.9\")",
            pixelWidth: 1320,
            pixelHeight: 2868,
            scale: 3,
            mediumWidth: 1128,
            mediumHeight: 528,
            topY: 276,
            rowPitchY: 642,
            cornerRadiusPixels: 68
        ),
        DevicePreset(
            id: "1290x2796",
            name: "iPhone 14/15/16 Pro Max & Plus (6.7\")",
            pixelWidth: 1290,
            pixelHeight: 2796,
            scale: 3,
            mediumWidth: 1092,
            mediumHeight: 510,
            topY: 267,
            rowPitchY: 624,
            cornerRadiusPixels: 66
        ),
        DevicePreset(
            id: "1206x2622",
            name: "iPhone 16 Pro (6.3\")",
            pixelWidth: 1206,
            pixelHeight: 2622,
            scale: 3,
            mediumWidth: 1044,
            mediumHeight: 486,
            topY: 252,
            rowPitchY: 594,
            cornerRadiusPixels: 64
        ),
        DevicePreset(
            id: "1179x2556",
            name: "iPhone 14 Pro / 15 / 15 Pro / 16 (6.1\")",
            pixelWidth: 1179,
            pixelHeight: 2556,
            scale: 3,
            mediumWidth: 1014,
            mediumHeight: 474,
            topY: 246,
            rowPitchY: 579,
            cornerRadiusPixels: 63
        ),
        DevicePreset(
            id: "1170x2532",
            name: "iPhone 12 / 13 / 14 / 16e (6.1\")",
            pixelWidth: 1170,
            pixelHeight: 2532,
            scale: 3,
            mediumWidth: 987,
            mediumHeight: 465,
            topY: 231,
            rowPitchY: 585,
            cornerRadiusPixels: 60
        ),
        DevicePreset(
            id: "1125x2436",
            name: "iPhone 12 mini / 13 mini / X / XS",
            pixelWidth: 1125,
            pixelHeight: 2436,
            scale: 3,
            mediumWidth: 987,
            mediumHeight: 465,
            topY: 213,
            rowPitchY: 564,
            cornerRadiusPixels: 60
        ),
        DevicePreset(
            id: "1284x2778",
            name: "iPhone 12/13 Pro Max / 14 Plus",
            pixelWidth: 1284,
            pixelHeight: 2778,
            scale: 3,
            mediumWidth: 1092,
            mediumHeight: 510,
            topY: 246,
            rowPitchY: 627,
            cornerRadiusPixels: 66
        ),
        DevicePreset(
            id: "1242x2688",
            name: "iPhone XS Max / 11 Pro Max",
            pixelWidth: 1242,
            pixelHeight: 2688,
            scale: 3,
            mediumWidth: 1080,
            mediumHeight: 507,
            topY: 228,
            rowPitchY: 609,
            cornerRadiusPixels: 64
        ),
        DevicePreset(
            id: "828x1792",
            name: "iPhone XR / 11",
            pixelWidth: 828,
            pixelHeight: 1792,
            scale: 2,
            mediumWidth: 720,
            mediumHeight: 338,
            topY: 152,
            rowPitchY: 406,
            cornerRadiusPixels: 42
        ),
        DevicePreset(
            id: "750x1334",
            name: "iPhone SE (2nd / 3rd gen)",
            pixelWidth: 750,
            pixelHeight: 1334,
            scale: 2,
            mediumWidth: 642,
            mediumHeight: 296,
            topY: 60,
            rowPitchY: 356,
            cornerRadiusPixels: 40
        )
    ]

    /// Finds an exact resolution match, or synthesizes a proportional fallback preset
    /// for unrecognized or newer iPhone resolutions (which should then be refined via Auto-Calibration).
    public static func bestMatch(pixelWidth: Int, pixelHeight: Int) -> (preset: DevicePreset, isExactMatch: Bool) {
        if let exact = all.first(where: { $0.pixelWidth == pixelWidth && $0.pixelHeight == pixelHeight }) {
            return (exact, true)
        }

        let safeW = max(320, pixelWidth)
        let safeH = max(568, pixelHeight)
        let aspect = Double(safeH) / Double(safeW)
        let isCompactHomeButton = aspect < 1.9

        let medW = Int((Double(safeW) * 0.855).rounded())
        let medH = Int((Double(medW) * 0.467).rounded())
        let topY = Int((Double(safeH) * (isCompactHomeButton ? 0.045 : 0.095)).rounded())
        let rowPitch = Int((Double(safeH) * (isCompactHomeButton ? 0.265 : 0.225)).rounded())
        let cornerR = (Double(medH) * 0.13).rounded()

        let synthesized = DevicePreset(
            id: "proportional-\(safeW)x\(safeH)",
            name: "Estimated (\(safeW)×\(safeH))",
            pixelWidth: safeW,
            pixelHeight: safeH,
            scale: safeW >= 1000 ? 3 : 2,
            mediumWidth: medW,
            mediumHeight: medH,
            topY: topY,
            rowPitchY: rowPitch,
            cornerRadiusPixels: cornerR
        )
        return (synthesized, false)
    }
}
