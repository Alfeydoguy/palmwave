import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ note: Notification) {
        if CommandLine.arguments.contains("--check-targets") { TargetFinder.checkScreen(); Log.flush(); exit(0) }
        AppModel.shared.launch()
    }
    func applicationWillTerminate(_ note: Notification) { AppModel.shared.quit() }
}

@main
struct PalmwaveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            // The letter P shows Pointer mode while the hand is not in use.
            if model.control == .pointer {
                Image(systemName: model.mode == .active ? "cursorarrow.rays" : model.mode.icon)
                if model.mode != .active { Text("P") }
            } else {
                Image(systemName: model.mode.icon)
            }
        }
    }
}
