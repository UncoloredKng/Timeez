import SwiftUI
import WatchKit
import TimeezKit

@main
struct TimeezWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AppModel(store: AppEnvironment.makeStore())

    var body: some Scene {
        WindowGroup {
            WatchRootView(model: model)
                .onAppear {
                    model.store.onPhaseFinished = { _ in WKInterfaceDevice.current().play(.notification) }
                    model.store.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.store.refresh() }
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
