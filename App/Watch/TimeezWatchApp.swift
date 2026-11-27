import SwiftUI
import WatchKit
import TimeezKit

@main
struct TimeezWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AppEnvironment.makeStore()

    var body: some Scene {
        WindowGroup {
            TimerScreen(store: store)
                .onAppear {
                    store.onPhaseFinished = { _ in WKInterfaceDevice.current().play(.notification) }
                    store.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refresh() }
                }
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        // Nécessaire pour recevoir les notifications push silencieuses de CloudKit.
        if AppEnvironment.isCloudSyncEnabled { WKApplication.shared().registerForRemoteNotifications() }
    }
}
