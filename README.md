# Stealth Stack — Invisible iPhone Widget Stack Cover

An iOS 17+ SwiftUI app and WidgetKit extension (`StealthStackApp` + `StealthStackWidget`) that masks a **Medium (4×2)** Widget Stack slot with the exact pixel region of your Home Screen wallpaper, making the widget stack blend into your background until you swipe vertically to reveal the stacked widgets underneath.

## Features

- **1-Tap 4-Quadrant Auto-Calibration:** Switching the widget to **Calibration Marker** renders a full-bleed Magenta / Cyan / Yellow / Green locator. `CalibrationDetector` isolates the exact `(x, y, width, height)` hardware pixel bounds on any iPhone model, Display Zoom, or iOS icon size.
- **Photos Screenshots Auto-Scanner:** Grants read access to your Photos `Screenshots` smart album and uses `ScreenshotAnalyzer` to automatically identify your latest Calibration Marker and matching Blank Home Screen screenshots—plus an **Auto-Scan When App Opens** mode.
- **Apple Shortcuts Automation (`AppIntents`):** Exposes *Set Stealth Wallpaper from Screenshot*, *Auto-Calibrate Stealth Slot*, *Auto-Scan Recent Screenshots*, and *Set Calibration Marker Mode* in the Apple Shortcuts app.
- **iOS 26/27 Liquid Glass Compatibility:** Renders the pre-cropped PNG slice directly in foreground `body` with `.containerBackgroundRemovable(false)` and `.widgetAccentedRenderingMode(.fullColor)` so the mask stays opaque instead of turning into frosted glass.
- **Nameless Home Screen Widget:** Uses an invisible `CFBundleDisplayName` (`U+2800`) on the host app so no widget label appears underneath without needing Large app icons.
- **Device Presets & 1px Fine-Tuning:** Built-in `DevicePresetCatalog` coordinates (`750×1334` through `1320×2868`) plus live `±1px` / `±4px` offset nudging.

## Project Structure

- `Packages/StealthWidgetCore/` — Cross-platform Swift 6 package (`Models`, `DevicePresets`, `ImageBuffer`, `CalibrationDetector`, `WallpaperCropper`, `ScreenshotAnalyzer`, `AppGroupStore`) with Swift Testing unit tests.
- `StealthStackApp/` — iOS companion app (`StealthStackApp`, `ContentView`, `StealthAppModel`, `CalibrationOverlayView`, `SetupGuideSheet`, `ScreenshotLibraryService`, `StealthProcessingService`, `StealthAppShortcuts`).
- `StealthStackWidget/` — WidgetKit extension (`StealthStackWidgetBundle`, `StealthCoverWidget`, `StealthSlotIntent`).
- `StealthStack.xcodeproj` & `project.yml` — Xcode project and XcodeGen specification.

## Building & Running on iPhone

1. Open `StealthStack.xcodeproj` in Xcode (or regenerate with `xcodegen generate` from `project.yml`).
2. Select your Apple Developer **Team** under **Signing & Capabilities** for both `StealthStackApp` and `StealthStackWidget`.
3. If changing bundle IDs (`com.stealthstack.app` / `com.stealthstack.app.widget`) or App Group (`group.com.stealthstack.shared`), update:
   - `StealthStackApp/StealthStackApp.entitlements`
   - `StealthStackWidget/StealthStackWidget.entitlements`
   - `StealthWidgetConstants.appGroupIdentifier` in `Packages/StealthWidgetCore/Sources/StealthWidgetCore/Models.swift`
4. Build and run the `StealthStackApp` scheme on your iPhone (`⌘R`).

## Using It on Your iPhone Home Screen

1. Long-press an empty area on your Home Screen → swipe right to the blank page → take a **clean wallpaper screenshot**.
2. Add the **Stealth Stack Cover** (Medium `4×2`) widget (search `Stealth Stack Cover` in the `+` Widget Gallery), stack your other Medium widgets underneath it, and drag **Stealth Stack Cover** to the top of the stack.
3. Long-press the stack → **Edit Stack** → turn **OFF** *Smart Rotate* and *Widget Suggestions*.
4. In the app (search `StealthStackApp` in Spotlight), select your slot (**Top**, **Middle**, or **Bottom**), enable **Show Calibration Marker on Widget**, take 1 Home Screen screenshot, and tap **Auto-Scan Recent Screenshots** (or enable **Auto-Scan When App Opens**).
5. Use **Default** or **Dark** Home Screen customization (not *Clear* or *Tinted*).

## Running Core Tests on macOS

```bash
swift test --package-path Packages/StealthWidgetCore
```
