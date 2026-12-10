import SwiftUI

@main
struct StealthStackApp: App {
    init() {
        StealthAppShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
