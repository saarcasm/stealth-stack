import AppIntents
import Foundation
import StealthWidgetCore

/// WidgetKit slot parameter exposed in the iPhone Home Screen "Edit Widget" sheet.
enum WidgetSlotOption: String, AppEnum, Sendable {
    case top
    case middle
    case bottom

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Home Screen Slot")

    static let caseDisplayRepresentations: [WidgetSlotOption: DisplayRepresentation] = [
        .top: DisplayRepresentation(title: "Top", subtitle: "Upper Medium (4×2) position"),
        .middle: DisplayRepresentation(title: "Middle", subtitle: "Center Medium (4×2) position"),
        .bottom: DisplayRepresentation(title: "Bottom", subtitle: "Lower Medium (4×2) position")
    ]

    var coreSlot: WidgetSlot {
        switch self {
        case .top: .top
        case .middle: .middle
        case .bottom: .bottom
        }
    }
}

/// Optional per-widget display override in "Edit Widget".
enum WidgetModeOverride: String, AppEnum, Sendable {
    case followApp
    case stealth
    case calibration

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Display Mode")

    static let caseDisplayRepresentations: [WidgetModeOverride: DisplayRepresentation] = [
        .followApp: DisplayRepresentation(title: "Auto (Controlled by App)", subtitle: "Uses the mode set inside Stealth Stack"),
        .stealth: DisplayRepresentation(title: "Invisible Cover", subtitle: "Masks this widget with your wallpaper slice"),
        .calibration: DisplayRepresentation(title: "Calibration Marker", subtitle: "Shows 4-quadrant marker for exact pixel mapping")
    ]
}

/// Configuration intent allowing each widget instance in a stack to target its exact Home Screen slot.
struct StealthSlotIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Stealth Stack Slot"
    static let description = IntentDescription("Assign this invisible cover widget to its Medium (4×2) Home Screen slot.")

    @Parameter(title: "Home Screen Slot", default: .top)
    var slot: WidgetSlotOption

    @Parameter(title: "Display Mode", default: .followApp)
    var modeOverride: WidgetModeOverride

    init() {}

    init(slot: WidgetSlotOption, modeOverride: WidgetModeOverride = .followApp) {
        self.slot = slot
        self.modeOverride = modeOverride
    }
}
