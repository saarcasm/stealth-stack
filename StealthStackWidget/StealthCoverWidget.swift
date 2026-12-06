import AppIntents
import StealthWidgetCore
import SwiftUI
import UIKit
import WidgetKit

struct StealthCoverEntry: TimelineEntry {
    let date: Date
    let slot: WidgetSlot
    let renderMode: SlotRenderMode
    let sliceData: Data?
    let isWidgetGalleryPreview: Bool
}

struct StealthCoverProvider: AppIntentTimelineProvider {
    private let store = AppGroupStore()

    func placeholder(in context: Context) -> StealthCoverEntry {
        StealthCoverEntry(
            date: .now,
            slot: .top,
            renderMode: .stealth,
            sliceData: nil,
            isWidgetGalleryPreview: true
        )
    }

    func snapshot(for configuration: StealthSlotIntent, in context: Context) async -> StealthCoverEntry {
        buildEntry(for: configuration, isPreview: context.isPreview)
    }

    func timeline(for configuration: StealthSlotIntent, in context: Context) async -> Timeline<StealthCoverEntry> {
        let entry = buildEntry(for: configuration, isPreview: context.isPreview)
        // Static image mask does not need periodic refreshes; app updates trigger explicit reloads.
        return Timeline(entries: [entry], policy: .never)
    }

    private func buildEntry(for configuration: StealthSlotIntent, isPreview: Bool) -> StealthCoverEntry {
        let slot = configuration.slot.coreSlot
        let slotConfig = store.configuration(for: slot)
        let resolvedMode: SlotRenderMode = switch configuration.modeOverride {
        case .followApp:
            slotConfig.mode
        case .stealth:
            .stealth
        case .calibration:
            .calibration
        }
        let sliceData = (resolvedMode == .stealth) ? store.loadSliceData(for: slot) : nil
        return StealthCoverEntry(
            date: .now,
            slot: slot,
            renderMode: resolvedMode,
            sliceData: sliceData,
            isWidgetGalleryPreview: isPreview
        )
    }
}

struct StealthCoverEntryView: View {
    @Environment(\.displayScale) private var displayScale
    let entry: StealthCoverEntry

    var body: some View {
        // Render the opaque wallpaper slice (or calibration pattern) directly in `body` as well as
        // `.containerBackground` so iOS 26+ Liquid Glass never strips it down to an empty frosted card.
        ZStack {
            backgroundContent
                .ignoresSafeArea()

            if entry.renderMode == .calibration {
                CalibrationBadgeOverlay(slot: entry.slot)
            } else if entry.sliceData == nil || entry.isWidgetGalleryPreview {
                SetupPromptOverlay(slot: entry.slot, isPreview: entry.isWidgetGalleryPreview)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetAccentable(false)
        .containerBackground(for: .widget) {
            backgroundContent
        }
    }

    @ViewBuilder
    private var backgroundContent: some View {
        switch entry.renderMode {
        case .calibration:
            CalibrationQuadrantGrid()
        case .stealth:
            if let sliceData = entry.sliceData,
               let image = UIImage(data: sliceData, scale: max(1.0, displayScale)) {
                FullColorWidgetImage(image: image)
            } else {
                LinearGradient(
                    colors: [Color(white: 0.14), Color(white: 0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }
}

/// Renders a pixel-matched wallpaper slice in full opaque color even in accented/glass widget environments.
private struct FullColorWidgetImage: View {
    let image: UIImage

    var body: some View {
        baseImage
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
    }

    @ViewBuilder
    private var baseImage: some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.medium)
                .widgetAccentedRenderingMode(.fullColor)
                .widgetAccentable(false)
        } else {
            Image(uiImage: image)
                .resizable()
                .interpolation(.medium)
                .widgetAccentable(false)
        }
    }
}

/// Full-bleed 4-Quadrant marker rendered edge-to-edge so `CalibrationDetector`
/// can map the widget's exact pixel rectangle `(x, y, width, height)` on any iPhone screen.
private struct CalibrationQuadrantGrid: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color(.sRGB, red: 1, green: 0, blue: 1, opacity: 1) // Top-Left: Magenta
                Color(.sRGB, red: 0, green: 1, blue: 1, opacity: 1) // Top-Right: Cyan
            }
            HStack(spacing: 0) {
                Color(.sRGB, red: 1, green: 1, blue: 0, opacity: 1) // Bottom-Left: Yellow
                Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 1) // Bottom-Right: Green
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetAccentable(false)
    }
}

/// Compact central pill kept well within the inner ~40% of the widget so all outer boundaries remain pure quadrant colors.
private struct CalibrationBadgeOverlay: View {
    let slot: WidgetSlot

    var body: some View {
        VStack(spacing: 2) {
            Text("CALIBRATE • \(slot.displayName.uppercased())")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Take screenshot")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.82), in: Capsule())
    }
}

private struct SetupPromptOverlay: View {
    let slot: WidgetSlot
    let isPreview: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "rectangle.dashed")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
            Text("Stealth Stack • \(slot.displayName)")
                .font(.headline)
                .foregroundStyle(.white)
            Text(isPreview
                 ? "Place at top of a Widget Stack & calibrate in app"
                 : "Tap to import wallpaper & map exact area")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

struct StealthCoverWidget: Widget {
    let kind: String = StealthWidgetConstants.widgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: StealthSlotIntent.self,
            provider: StealthCoverProvider()
        ) { entry in
            StealthCoverEntryView(entry: entry)
        }
        .configurationDisplayName("Stealth Stack Cover")
        .description("Masks a Medium (4×2) widget slot with your exact wallpaper until you scroll the stack.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
        .containerBackgroundRemovable(false)
    }
}
