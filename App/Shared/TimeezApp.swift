import SwiftUI
import TimeezKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@main
struct TimeezApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = AppEnvironment.makeStore()

    var body: some Scene {
        WindowGroup {
            TimerScreen(store: store)
                .onAppear { store.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refresh() }
                }
        }
        #if os(macOS)
        .defaultSize(width: 420, height: 560)
        .windowResizability(.contentMinSize)
        #endif
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Nécessaire pour recevoir les notifications push silencieuses de CloudKit.
        if AppEnvironment.isCloudSyncEnabled { NSApplication.shared.registerForRemoteNotifications() }
    }
}
#else
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Nécessaire pour recevoir les notifications push silencieuses de CloudKit.
        if AppEnvironment.isCloudSyncEnabled { application.registerForRemoteNotifications() }
        return true
    }
}
#endif
