import SwiftUI

/// Step-by-step instructions for stacking the invisible cover widget and automating updates via Photos & Shortcuts.
struct SetupGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let stackSteps: [(icon: String, title: String, detail: String)] = [
        (
            "1.circle.fill",
            "Capture Your Empty Wallpaper",
            "Long-press an empty spot on your Home Screen to enter jiggle mode, swipe right to the blank page with no icons, and take a screenshot."
        ),
        (
            "2.circle.fill",
            "Auto-Scan Instead of Picking Files",
            "Enable \"Show Calibration Marker on Widget\", screenshot your Home Screen once, then tap \"Auto-Scan Recent Screenshots\" (or enable \"Auto-Scan When App Opens\") to map & crop automatically."
        ),
        (
            "3.circle.fill",
            "Place at Top of Your Widget Stack",
            "Drag your other Medium widgets behind the cover widget, then open Edit Stack and turn OFF \"Smart Rotate\" and \"Widget Suggestions\"."
        ),
        (
            "exclamationmark.triangle.fill",
            "Appearance Note",
            "Use Default or Dark Home Screen style (not Clear or Tinted) so iOS renders the full-color image without frosting or tinting."
        )
    ]

    private let shortcutSteps: [(icon: String, title: String, detail: String)] = [
        (
            "bolt.circle.fill",
            "1-Tap Blank Page Shortcut",
            "In Apple Shortcuts, create a shortcut: 1) Go to Home Screen → 2) Wait 1 second → 3) Take Screenshot → 4) \"Set Stealth Wallpaper from Screenshot\" (or \"Auto-Calibrate Stealth Slot\")."
        ),
        (
            "sparkles.rectangle.stack",
            "Shortcut Action: Auto-Scan",
            "You can also trigger \"Auto-Scan Recent Screenshots\" or \"Set Calibration Marker Mode\" directly from Shortcuts or Siri after taking screenshots."
        )
    ]

    var body: some View {
        NavigationStack {
            List {
                Section("Home Screen Stack Setup") {
                    ForEach(stackSteps, id: \.title) { step in
                        stepRow(icon: step.icon, title: step.title, detail: step.detail)
                    }
                }

                Section("Apple Shortcuts Automation") {
                    ForEach(shortcutSteps, id: \.title) { step in
                        stepRow(icon: step.icon, title: step.title, detail: step.detail)
                    }
                }
            }
            .navigationTitle("Setup & Automation Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func stepRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(icon.contains("triangle") ? Color.orange : Color.accentColor)
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
