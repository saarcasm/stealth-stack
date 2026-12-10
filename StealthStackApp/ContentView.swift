import PhotosUI
import StealthWidgetCore
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = StealthAppModel()
    @State private var cleanWallpaperItem: PhotosPickerItem?
    @State private var calibrationShotItem: PhotosPickerItem?
    @State private var showingGuide = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    slotSelectorCard
                    previewCard
                    feedbackBanner
                    autoScanCard
                    wallpaperStepCard
                    calibrationStepCard
                    fineTuningCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Stealth Stack")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingGuide = true
                    } label: {
                        Label("Guide", systemImage: "questionmark.circle")
                    }
                }
            }
            .sheet(isPresented: $showingGuide) {
                SetupGuideSheet()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await model.handleSceneDidBecomeActive() }
                }
            }
            .onChange(of: cleanWallpaperItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await model.importCleanWallpaper(rawData: data)
                    }
                    cleanWallpaperItem = nil
                }
            }
            .onChange(of: calibrationShotItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await model.importCalibrationScreenshot(rawData: data)
                    }
                    calibrationShotItem = nil
                }
            }
        }
    }

    // MARK: - Sections

    private var slotSelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Medium (4×2) Stack Slot")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                slotStatusPill
            }

            Picker("Widget Slot", selection: $model.selectedSlot) {
                ForEach(WidgetSlot.allCases) { slot in
                    Text(slot.displayName).tag(slot)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var slotStatusPill: some View {
        let config = model.activeConfiguration
        if config.mode == .calibration {
            statusPill("Calibration Active", tint: .purple)
        } else if config.mappingSource == .autoCalibrated {
            statusPill("Pixel-Locked", tint: .green)
        } else if config.baseRect != nil {
            statusPill("Preset", tint: .blue)
        } else {
            statusPill("Unmapped", tint: .orange)
        }
    }

    private func statusPill(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }

    private var previewCard: some View {
        VStack(spacing: 10) {
            CalibrationOverlayView(
                wallpaperImage: model.cleanWallpaperImage,
                sliceImage: model.selectedSliceImage,
                configuration: model.activeConfiguration,
                showGuideOutline: model.showGuideOutline
            )

            HStack {
                if let rect = model.activeConfiguration.effectiveRect {
                    Text("Area: x=\(rect.x) y=\(rect.y) • \(rect.width)×\(rect.height)px")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Import or auto-scan screenshots to preview")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Outline", isOn: $model.showGuideOutline)
                    .toggleStyle(.button)
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var feedbackBanner: some View {
        if !model.isAppGroupActive {
            bannerRow(
                text: "App Group (\(StealthWidgetConstants.appGroupIdentifier)) is not active. Enable matching App Groups on both targets under Signing & Capabilities so the widget can read your wallpaper slice.",
                systemImage: "exclamationmark.shield.fill",
                tint: .orange
            )
        }
        if let error = model.errorMessage {
            bannerRow(text: error, systemImage: "exclamationmark.triangle.fill", tint: .red)
        } else if let status = model.statusMessage {
            bannerRow(text: status, systemImage: "checkmark.circle.fill", tint: .green)
        }
    }

    private func bannerRow(text: String, systemImage: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var autoScanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Auto-Detect From Screenshots", systemImage: "sparkles.rectangle.stack")
                    .font(.headline)
                Spacer()
                Button("Shortcuts") {
                    showingGuide = true
                }
                .font(.caption.weight(.semibold))
            }

            Text("Automatically grabs your newest blank Home Screen and Calibration Marker screenshots from Photos, pairs them, locks exact pixels, and updates the widget.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button {
                Task { await model.autoScanRecentScreenshots() }
            } label: {
                HStack {
                    if model.isProcessing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text("Auto-Scan Recent Screenshots")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isProcessing)

            Toggle("Auto-Scan When App Opens", isOn: $model.autoScanOnOpen)
                .font(.subheadline)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var wallpaperStepCard: some View {
        let hasWallpaper = model.manifest.hasCleanWallpaper
        return VStack(alignment: .leading, spacing: 10) {
            Label("Manual Step 1: Blank Wallpaper", systemImage: "photo.on.rectangle")
                .font(.headline)

            Text("Take a screenshot of an empty Home Screen page (swipe right in jiggle mode) so the widget matches your exact wallpaper blur and dimming.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            PhotosPicker(selection: $cleanWallpaperItem, matching: .images) {
                HStack {
                    Image(systemName: hasWallpaper ? "arrow.triangle.2.circlepath" : "plus.circle.fill")
                    Text(hasWallpaper ? "Replace Clean Wallpaper Screenshot" : "Import Clean Wallpaper Screenshot")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.isProcessing)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var calibrationStepCard: some View {
        let isProcessing = model.isProcessing
        return VStack(alignment: .leading, spacing: 12) {
            Label("Manual Step 2: Calibration Marker", systemImage: "viewfinder")
                .font(.headline)

            Text("Turn on Calibration Marker so the widget renders a 4-color locator on your Home Screen, take 1 screenshot, then auto-scan or import it below.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Toggle(
                "Show Calibration Marker on Widget",
                isOn: Binding(
                    get: { model.isCalibrationModeActive },
                    set: { model.setCalibrationMode($0) }
                )
            )
            .tint(.purple)

            PhotosPicker(selection: $calibrationShotItem, matching: .images) {
                HStack {
                    if isProcessing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "scope")
                    }
                    Text("Import Calibration Screenshot & Auto-Map")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isProcessing)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var fineTuningCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Presets & 1px Fine-Tuning", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                Button("Reset") {
                    model.resetOffsets()
                }
                .font(.caption.weight(.semibold))
                .disabled(model.activeConfiguration.offset == .zero)
            }

            Picker(
                "iPhone Preset",
                selection: Binding(
                    get: { model.selectedPresetID },
                    set: { newID in
                        if let preset = model.availablePresets.first(where: { $0.id == newID }) {
                            model.applyPreset(preset)
                        }
                    }
                )
            ) {
                ForEach(model.availablePresets) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }

            let offset = model.activeConfiguration.offset
            Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                nudgeRow(title: "X Pos", value: offset.dx) { delta in model.nudge(dx: delta) }
                nudgeRow(title: "Y Pos", value: offset.dy) { delta in model.nudge(dy: delta) }
                nudgeRow(title: "Width", value: offset.dw) { delta in model.nudge(dw: delta) }
                nudgeRow(title: "Height", value: offset.dh) { delta in model.nudge(dh: delta) }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nudgeRow(title: String, value: Int, onDelta: @escaping (Int) -> Void) -> some View {
        GridRow {
            Text(title)
                .font(.subheadline)
                .frame(width: 56, alignment: .leading)
            Text("\(value >= 0 ? "+" : "")\(value) px")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Spacer()
            HStack(spacing: 6) {
                nudgeButton("-4", delta: -4, action: onDelta)
                nudgeButton("-1", delta: -1, action: onDelta)
                nudgeButton("+1", delta: 1, action: onDelta)
                nudgeButton("+4", delta: 4, action: onDelta)
            }
        }
    }

    private func nudgeButton(_ label: String, delta: Int, action: @escaping (Int) -> Void) -> some View {
        Button(label) {
            action(delta)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(model.activeConfiguration.baseRect == nil)
    }
}
