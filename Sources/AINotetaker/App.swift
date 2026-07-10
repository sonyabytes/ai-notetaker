import AppKit
import SwiftUI

@main
struct AINotetakerApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var store = SessionStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 580)
                .onAppear {
                    // Behave like a regular app even when launched from a terminal.
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
    }
}
