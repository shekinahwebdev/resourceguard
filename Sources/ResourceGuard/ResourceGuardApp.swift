import AppKit
import SwiftUI

@main
struct ResourceGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup(id: "dashboard") {
            MenuBarView(model: model)
        }
        .defaultSize(width: 380, height: 640)
        .defaultPosition(.topTrailing)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            StatusLabel(health: model.health)
        }
        .menuBarExtraStyle(.window)

        Window("ResourceGuard Settings", id: "settings") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)

        Window("Large Files", id: "large-files") {
            LargeFilesView(model: model)
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.applicationIconImage = StatusIcon.dockIcon()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
