import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Nötig, damit ein per `swift run` gestartetes Binary ein normales Fenster + Dock-Icon bekommt
        NSApp.setActivationPolicy(.regular)
        setDevelopmentIconIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Im fertigen .app-Bundle kommt das Icon aus dem Info.plist.
    /// Bei `swift run` / Xcode gibt es kein Bundle, dann laden wir das PNG aus dem Repo.
    private func setDevelopmentIconIfNeeded() {
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil else { return }
        let iconURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // SimDrop
            .deletingLastPathComponent()   // Sources
            .deletingLastPathComponent()   // Repo-Root
            .appendingPathComponent("Resources/AppIcon-1024.png")
        if let image = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = image
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct SimDropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("SimDrop", id: "main") {
            ContentView()
                .environment(model)
        }
        .windowResizability(.contentMinSize)
    }
}
