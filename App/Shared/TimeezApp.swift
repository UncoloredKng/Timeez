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
    @State private var model = AppModel(store: AppEnvironment.makeStore())

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .onAppear { model.store.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { model.store.refresh() }
                }
        }
        #if os(macOS)
        .defaultSize(width: 480, height: 680)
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

    /// iPhone : portrait partout, paysage seulement sur l'écran du timer pendant une session.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationPolicy.supportedOrientations }
    }
}
#endif
